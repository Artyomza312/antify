mod serve;
mod client;
mod library;
mod vectors;
fn main() {
    let a: Vec<String> = std::env::args().collect();
    match a.get(1).map(|s| s.as_str()) {
        Some("serve") => serve::run(),
        Some("client") => client::run(),
        Some("vectors") => vectors::run(),
        _ => eprintln!("fake serve|client|vectors"),
    }
}
