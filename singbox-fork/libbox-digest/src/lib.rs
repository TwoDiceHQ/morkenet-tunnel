use sha2::{Digest as _, Sha256};
use std::fmt;
use std::fs::File;
use std::io::{self, ErrorKind, Read, Seek, SeekFrom};
use std::path::Path;

const AR_MAGIC: &[u8; 8] = b"!<arch>\n";
const FAT_MAGIC: u32 = 0xCAFE_BABE;
const FAT_MAGIC_64: u32 = 0xCAFE_BABF;
const HEADER: u64 = 60;
const CHUNK: usize = 4 << 20;

#[derive(Debug)]
pub enum Error {
    Read(io::Error),
    Malformed { at: u64, what: &'static str },
}

impl fmt::Display for Error {
    fn fmt(&self, f: &mut fmt::Formatter) -> fmt::Result {
        match self {
            Error::Read(why) => write!(f, "cannot read: {why}"),
            Error::Malformed { at, what } => write!(f, "not a well-formed archive at byte {at}: {what}"),
        }
    }
}

impl std::error::Error for Error {}

impl From<io::Error> for Error {
    fn from(why: io::Error) -> Self {
        Error::Read(why)
    }
}

fn malformed(at: u64, what: &'static str) -> Error {
    Error::Malformed { at, what }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord)]
pub struct Blank {
    pub from: u64,
    pub to: u64,
    pub byte: u8,
}

#[derive(Clone, Copy, PartialEq, Eq)]
pub struct Canonical(pub [u8; 32]);

impl fmt::Display for Canonical {
    fn fmt(&self, f: &mut fmt::Formatter) -> fmt::Result {
        self.0.iter().try_for_each(|byte| write!(f, "{byte:02x}"))
    }
}

impl fmt::Debug for Canonical {
    fn fmt(&self, f: &mut fmt::Formatter) -> fmt::Result {
        fmt::Display::fmt(self, f)
    }
}

struct Source<R> {
    inner: R,
    len: u64,
}

impl<R: Read + Seek> Source<R> {
    fn new(mut inner: R) -> io::Result<Self> {
        let len = inner.seek(SeekFrom::End(0))?;
        Ok(Source { inner, len })
    }

    fn at_most(&mut self, at: u64, len: u64) -> io::Result<Vec<u8>> {
        let end = at.saturating_add(len).min(self.len);
        if at >= end {
            return Ok(Vec::new());
        }
        let mut out = vec![0; (end - at) as usize];
        self.inner.seek(SeekFrom::Start(at))?;
        self.inner.read_exact(&mut out)?;
        Ok(out)
    }

    fn exactly<const N: usize>(&mut self, at: u64) -> Result<Option<[u8; N]>, Error> {
        let mut out = [0; N];
        if at.checked_add(N as u64).is_none_or(|end| end > self.len) {
            return Ok(None);
        }
        self.inner.seek(SeekFrom::Start(at))?;
        match self.inner.read_exact(&mut out) {
            Ok(()) => Ok(Some(out)),
            Err(why) if why.kind() == ErrorKind::UnexpectedEof => Ok(None),
            Err(why) => Err(why.into()),
        }
    }
}

fn archives<R: Read + Seek>(source: &mut Source<R>) -> Result<Vec<(u64, u64)>, Error> {
    let head = if source.len >= 8 { source.exactly::<8>(0)? } else { None };
    let magic = head.map_or(0, |head| u32::from_be_bytes([head[0], head[1], head[2], head[3]]));
    if magic != FAT_MAGIC && magic != FAT_MAGIC_64 {
        return Ok(vec![(0, source.len)]);
    }
    let count = head.map_or(0, |head| u32::from_be_bytes([head[4], head[5], head[6], head[7]]));
    let wide = magic == FAT_MAGIC_64;
    let entry: u64 = if wide { 32 } else { 20 };
    (0..u64::from(count))
        .map(|i| {
            let at = 8 + entry * i;
            let fields = source.at_most(at, entry)?;
            if fields.len() as u64 != entry {
                return Err(malformed(at, "the universal header lists more architectures than it holds"));
            }
            let (offset, size) = if wide {
                (be64(&fields[8..16]), be64(&fields[16..24]))
            } else {
                (u64::from(be32(&fields[8..12])), u64::from(be32(&fields[12..16])))
            };
            let end = offset.checked_add(size).ok_or_else(|| malformed(at, "an architecture ends past 2^64"))?;
            Ok((offset, end))
        })
        .collect()
}

fn be32(bytes: &[u8]) -> u32 {
    u32::from_be_bytes([bytes[0], bytes[1], bytes[2], bytes[3]])
}

fn be64(bytes: &[u8]) -> u64 {
    u64::from_be_bytes([bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7]])
}

fn member_size(field: &[u8]) -> Option<u64> {
    let text = std::str::from_utf8(field).ok()?.trim();
    if text.is_empty() || !text.bytes().all(|b| b.is_ascii_digit()) {
        return None;
    }
    text.parse().ok()
}

struct Member {
    at: u64,
    size: u64,
}

impl Member {
    fn data(&self) -> u64 {
        self.at + HEADER
    }

    fn end(&self) -> u64 {
        self.data() + self.size
    }
}

fn name<R: Read + Seek>(source: &mut Source<R>, member: &Member, header: &[u8; 60]) -> Result<(String, u64), Error> {
    let short = std::str::from_utf8(&header[..16]).map_err(|_| malformed(member.at, "a member name is not UTF-8"))?;
    let short = short.trim();
    let Some(length) = short.strip_prefix("#1/") else {
        return Ok((short.to_string(), member.data()));
    };
    let length: u64 = length.trim().parse().map_err(|_| malformed(member.at, "a long member name has no length"))?;
    let raw = source.at_most(member.data(), length)?;
    let end = raw.iter().rposition(|&b| b != 0).map_or(0, |last| last + 1);
    let long = String::from_utf8(raw[..end].to_vec()).map_err(|_| malformed(member.at, "a long member name is not UTF-8"))?;
    Ok((long, member.data() + length))
}

fn word(bytes: &[u8], at: u64, wide: bool) -> Option<u64> {
    let at = usize::try_from(at).ok()?;
    if wide {
        bytes.get(at..at.checked_add(8)?).map(|b| u64::from_le_bytes(b.try_into().unwrap_or_default()))
    } else {
        bytes.get(at..at.checked_add(4)?).map(|b| u64::from(u32::from_le_bytes(b.try_into().unwrap_or_default())))
    }
}

fn symbol_pad<R: Read + Seek>(source: &mut Source<R>, member: &Member, start: u64, wide: bool) -> Result<Option<Blank>, Error> {
    let bad = |what| malformed(start, what);
    let body = source.at_most(start, member.end().saturating_sub(start))?;
    let (width, entry): (u64, u64) = if wide { (8, 16) } else { (4, 8) };
    let ranlib_size = word(&body, 0, wide).ok_or_else(|| bad("the symbol index has no size"))?;
    let table = width.checked_add(ranlib_size).ok_or_else(|| bad("the symbol index is longer than its member"))?;
    let str_size = word(&body, table, wide).ok_or_else(|| bad("the symbol index has no string table"))?;
    let strings = table + width;
    let strings_end = strings.checked_add(str_size).filter(|end| *end <= body.len() as u64);
    let strings_end = strings_end.ok_or_else(|| bad("the string table runs past its member"))?;
    let mut used = 0;
    for i in 0..ranlib_size / entry {
        let strx = word(&body, width + i * entry, wide).ok_or_else(|| bad("the symbol index is longer than its member"))?;
        let from = strings.checked_add(strx).filter(|from| *from < strings_end);
        let from = from.ok_or_else(|| bad("a symbol name starts past the string table"))? as usize;
        let nul = body[from..strings_end as usize].iter().position(|&b| b == 0);
        let nul = nul.ok_or_else(|| bad("a symbol name has no terminator in the string table"))?;
        used = used.max(from as u64 + nul as u64 + 1 - strings);
    }
    Ok((used < str_size).then_some(Blank { from: start + strings + used, to: start + strings_end, byte: 0 }))
}

pub fn blanks<R: Read + Seek>(reader: R) -> Result<Vec<Blank>, Error> {
    let mut source = Source::new(reader)?;
    let mut out = Vec::new();
    for (start, end) in archives(&mut source)? {
        if source.exactly::<8>(start)?.as_ref() != Some(AR_MAGIC) {
            continue;
        }
        let mut at = start + AR_MAGIC.len() as u64;
        while at.checked_add(HEADER).is_some_and(|after| after <= end) {
            let Some(header) = source.exactly::<60>(at)? else { break };
            if &header[58..60] != b"`\n" {
                break;
            }
            let Some(size) = member_size(&header[48..58]) else { break };
            let member = Member { at, size };
            if member.data().checked_add(size).is_none() {
                return Err(malformed(at, "a member ends past 2^64"));
            }
            out.push(Blank { from: at + 16, to: at + 28, byte: b' ' });
            let (name, data) = name(&mut source, &member, &header)?;
            if name.starts_with("__.SYMDEF") {
                out.extend(symbol_pad(&mut source, &member, data, name.ends_with("_64"))?);
            }
            at = member.end() + size % 2;
        }
    }
    out.sort();
    Ok(out)
}

pub fn hash<R: Read + Seek>(mut reader: R, blanks: &[Blank]) -> Result<Canonical, Error> {
    reader.seek(SeekFrom::Start(0))?;
    let mut hasher = Sha256::new();
    let mut buffer = vec![0; CHUNK];
    let mut offset = 0u64;
    let mut next = 0;
    loop {
        let n = match reader.read(&mut buffer) {
            Ok(0) => break,
            Ok(n) => n,
            Err(why) if why.kind() == ErrorKind::Interrupted => continue,
            Err(why) => return Err(why.into()),
        };
        let chunk = &mut buffer[..n];
        let end = offset + n as u64;
        while next < blanks.len() && blanks[next].to <= offset {
            next += 1;
        }
        for blank in blanks[next..].iter().take_while(|blank| blank.from < end) {
            let from = blank.from.max(offset) - offset;
            let to = blank.to.min(end) - offset;
            chunk[from as usize..to as usize].fill(blank.byte);
        }
        hasher.update(&*chunk);
        offset = end;
    }
    let mut out = [0; 32];
    out.copy_from_slice(&hasher.finalize());
    Ok(Canonical(out))
}

pub fn digest<R: Read + Seek>(mut reader: R) -> Result<Canonical, Error> {
    let blanks = blanks(&mut reader)?;
    hash(reader, &blanks)
}

pub fn digest_file(path: &Path) -> Result<Canonical, Error> {
    digest(File::open(path)?)
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::io::Cursor;

    fn member(name: &str, mtime: &str, body: &[u8]) -> Vec<u8> {
        let mut m = format!("{name:<16}{mtime:<12}{:<6}{:<6}{:<8}{:<10}`\n", "0", "0", "100644", body.len()).into_bytes();
        m.extend_from_slice(body);
        if body.len() % 2 == 1 {
            m.push(b'\n');
        }
        m
    }

    fn symdef(name: &str, pad: u8) -> Vec<u8> {
        let mut body = Vec::new();
        for word in [8u32, 0, 0, 12] {
            body.extend_from_slice(&word.to_le_bytes());
        }
        body.extend_from_slice(b"_main\0");
        body.extend_from_slice(&[pad; 6]);
        member(name, "1700000000", &body)
    }

    fn archive(pad: u8, mtime: &str) -> Vec<u8> {
        let mut a = AR_MAGIC.to_vec();
        let mut sym = symdef("__.SYMDEF", pad);
        sym[16..28].copy_from_slice(format!("{mtime:<12}").as_bytes());
        a.extend_from_slice(&sym);
        a.extend_from_slice(&member("a.o", "1700000001", b"object-bytes!"));
        a
    }

    fn canonical(bytes: &[u8]) -> Vec<u8> {
        let blanks = blanks(Cursor::new(bytes)).unwrap();
        let mut out = bytes.to_vec();
        for blank in blanks {
            out[blank.from as usize..blank.to as usize].fill(blank.byte);
        }
        out
    }

    fn sum(bytes: &[u8]) -> String {
        digest(Cursor::new(bytes)).unwrap().to_string()
    }

    fn fat(archives: &[&[u8]], wide: bool) -> (Vec<u8>, Vec<(u64, u64)>) {
        let entry = if wide { 32 } else { 20 };
        let mut out = (if wide { FAT_MAGIC_64 } else { FAT_MAGIC }).to_be_bytes().to_vec();
        out.extend_from_slice(&(archives.len() as u32).to_be_bytes());
        let mut offset = 8 + entry * archives.len();
        let mut ranges = Vec::new();
        for arch in archives {
            out.extend_from_slice(&[0; 8]);
            if wide {
                out.extend_from_slice(&(offset as u64).to_be_bytes());
                out.extend_from_slice(&(arch.len() as u64).to_be_bytes());
                out.extend_from_slice(&[0; 8]);
            } else {
                out.extend_from_slice(&(offset as u32).to_be_bytes());
                out.extend_from_slice(&(arch.len() as u32).to_be_bytes());
                out.extend_from_slice(&[0; 4]);
            }
            ranges.push((offset as u64, (offset + arch.len()) as u64));
            offset += arch.len();
        }
        archives.iter().for_each(|arch| out.extend_from_slice(arch));
        (out, ranges)
    }

    #[test]
    fn the_date_and_the_pad_are_blanked() {
        let one = archive(0xAA, "1700000000");
        let two = archive(0x55, "1800000000");
        assert_ne!(one, two);
        assert_eq!(canonical(&one), canonical(&two));
        assert_eq!(sum(&one), sum(&two));
        assert_eq!(sum(&one), sum(&archive(0, "")));
    }

    #[test]
    fn a_canonical_archive_is_its_own_canonical_form() {
        let once = canonical(&archive(0x11, "1700000000"));
        assert_eq!(canonical(&once), once);
        assert_eq!(&once[8 + 16..8 + 28], b"            ");
    }

    #[test]
    fn object_bytes_are_hashed_as_they_are() {
        let one = archive(0xAA, "1700000000");
        let blanked = canonical(&one);
        let object = one.len() - 60 - 14;
        assert_eq!(&blanked[object + 60..], &one[object + 60..]);
        assert_eq!(&blanked[object + 16..object + 28], b"            ");
    }

    #[test]
    fn a_long_symdef_name_and_the_wide_index() {
        let mut body = Vec::new();
        for word in [16u64, 0, 0, 16] {
            body.extend_from_slice(&word.to_le_bytes());
        }
        body.extend_from_slice(b"_x\0");
        body.extend_from_slice(&[0xEE; 13]);
        let mut named = b"__.SYMDEF_64\0\0\0\0".to_vec();
        named.extend_from_slice(&body);
        let mut a = AR_MAGIC.to_vec();
        a.extend_from_slice(&member("#1/16", "1", &named));
        let blanked = canonical(&a);
        assert!(blanked.ends_with(&[b'_', b'x', 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]));
        assert_eq!(blanks(Cursor::new(&a)).unwrap().len(), 2);
    }

    #[test]
    fn a_universal_file_is_read_per_architecture() {
        for wide in [false, true] {
            let a = archive(0xAA, "1700000000");
            let b = archive(0x11, "1900000000");
            let (file, ranges) = fat(&[&a, &b], wide);
            let twin = canonical(&archive(0, "1700000000"));
            let blanked = canonical(&file);
            for (from, to) in ranges {
                assert_eq!(&blanked[from as usize..to as usize], &twin[..]);
            }
        }
    }

    #[test]
    fn what_is_not_an_archive_is_hashed_as_it_is() {
        assert!(blanks(Cursor::new(b"just some bytes")).unwrap().is_empty());
        assert_eq!(sum(b""), "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855");
        assert_eq!(sum(b"abc"), "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad");
    }

    #[test]
    fn a_walk_stops_at_a_header_it_cannot_read() {
        let mut a = archive(0xAA, "1700000000");
        a.extend_from_slice(b"garbage that is no header at all, and long enough to be read as one");
        assert_eq!(blanks(Cursor::new(&a)).unwrap().len(), 3);
    }

    #[test]
    fn a_blank_across_chunks_is_applied_to_each() {
        let mut data = vec![7u8; CHUNK * 2 + 10];
        let blank = Blank { from: CHUNK as u64 - 3, to: CHUNK as u64 + 5, byte: 1 };
        let ours = hash(Cursor::new(&data), &[blank]).unwrap();
        data[CHUNK - 3..CHUNK + 5].fill(1);
        let mut expected = [0; 32];
        expected.copy_from_slice(&Sha256::digest(&data));
        assert_eq!(ours, Canonical(expected));
    }

    #[test]
    fn a_broken_index_or_header_is_an_error() {
        let mut short = FAT_MAGIC.to_be_bytes().to_vec();
        short.extend_from_slice(&3u32.to_be_bytes());
        assert!(matches!(blanks(Cursor::new(&short)), Err(Error::Malformed { at: 8, .. })));
        let mut a = archive(0xAA, "1700000000");
        a[8 + 60..8 + 64].copy_from_slice(&800u32.to_le_bytes());
        assert!(matches!(blanks(Cursor::new(&a)), Err(Error::Malformed { .. })));
        let mut a = archive(0xAA, "1700000000");
        a[8 + 60 + 12..8 + 60 + 16].copy_from_slice(&5u32.to_le_bytes());
        let err = blanks(Cursor::new(&a)).unwrap_err();
        assert_eq!(err.to_string(), "not a well-formed archive at byte 68: a symbol name has no terminator in the string table");
    }
}
