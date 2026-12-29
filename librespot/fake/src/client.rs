//! The real librespot, against the fake: proves the fake, and gives the requests ours must equal.
use librespot_audio::{AudioDecrypt, AudioFile};
use librespot_core::{FileId, Session, SessionConfig, SpotifyUri, authentication::Credentials};
use librespot_metadata::{Lyrics, Metadata, Playlist, audio::{AudioFileFormat, AudioItem}};
use std::io::{Read, Seek, SeekFrom};
#[tokio::main]
pub async fn run() {
    env_logger::init();
    let mut cfg = SessionConfig::default(); cfg.device_id = std::env::var("FAKE_DEVICE").unwrap();
    let s = Session::new(cfg, None);
    s.connect(Credentials::with_access_token("oauth-access"), false).await.unwrap();
    tokio::time::sleep(std::time::Duration::from_millis(500)).await;
    let uri = SpotifyUri::from_uri(&std::env::var("FAKE_TRACK").unwrap()).unwrap();
    let item = AudioItem::get_file(&s, uri.clone()).await.unwrap();
    println!("{} {:?}", item.name, item.availability);
    let file: FileId = item.files[&AudioFileFormat::OGG_VORBIS_320];
    let enc = AudioFile::open(&s, file, 40 * 1024).await.unwrap();
    let id = (&uri).try_into().unwrap();
    let key = s.audio_key().request(id, file).await.unwrap();
    let mut out = vec![];
    let path = std::env::var("FAKE_OUT").unwrap();
    std::thread::spawn(move || { let mut d = AudioDecrypt::new(Some(key), enc); d.seek(SeekFrom::Start(0xa7)).unwrap(); d.read_to_end(&mut out).unwrap(); std::fs::write(path, &out).unwrap(); println!("{} bytes", out.len()); }).join().unwrap();
    let m = s.mercury().get("hm://some/thing").unwrap().await.unwrap(); println!("mercury {:?}", String::from_utf8(m.payload.concat()));
    let l = Lyrics::get(&s, &id).await.unwrap(); println!("{} lines", l.lyrics.lines.len());
    let pl = SpotifyUri::from_uri("spotify:playlist:37i9dQZF1DXbIbVYph0Zr5").unwrap();
    let pl = match pl { SpotifyUri::Playlist { id, .. } => id, _ => panic!() };
    println!("{} bytes of playlist", s.spclient().get_playlist_range(&pl, 0, 100).await.unwrap().len());
    println!("{} liked", s.spclient().get_collection_page("collection", "", 500).await.unwrap().items.len());
    println!("{} root", s.spclient().get_rootlist(0, Some(500)).await.unwrap().len());
    println!("{} found", s.spclient().get_context("spotify:search:two+words").await.unwrap().pages[0].tracks.len());
    let _ = Playlist::get;
}
