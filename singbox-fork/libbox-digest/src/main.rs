use std::io::{self, Write};
use std::path::PathBuf;
use std::process::ExitCode;

fn main() -> ExitCode {
    let paths: Vec<PathBuf> = std::env::args_os().skip(1).map(PathBuf::from).collect();
    if paths.is_empty() || paths.iter().any(|path| path.as_os_str() == "-h" || path.as_os_str() == "--help") {
        let _ = writeln!(
            io::stderr(),
            "usage: libbox-digest <Libbox>…\nPrints the canonical SHA-256 of each Libbox static library, then its path."
        );
        return ExitCode::from(2);
    }
    let mut out = io::stdout().lock();
    for path in &paths {
        match libbox_digest::digest_file(path) {
            Ok(sum) => {
                let _ = writeln!(out, "{sum} {}", path.display());
            }
            Err(why) => {
                let _ = writeln!(io::stderr(), "libbox-digest: {}: {why}", path.display());
                return ExitCode::FAILURE;
            }
        }
    }
    ExitCode::SUCCESS
}
