use crate::environment::{Environment, NativeEnv};
use std::sync::{Arc, Mutex};
use stremio_core::runtime::Env;
use tokio::io::{AsyncReadExt, AsyncWriteExt};

struct Server {
    url: String,
    requests: Arc<Mutex<Vec<String>>>,
    task: tokio::task::JoinHandle<()>,
}
impl Drop for Server {
    fn drop(&mut self) {
        self.task.abort();
    }
}
impl Server {
    async fn start(reply: impl Fn(&str, u16) -> String + Send + 'static) -> Self {
        let listener = tokio::net::TcpListener::bind("127.0.0.1:0").await.unwrap();
        let port = listener.local_addr().unwrap().port();
        let requests = Arc::new(Mutex::new(Vec::new()));
        let saved = requests.clone();
        let task = tokio::spawn(async move {
            loop {
                let (mut socket, _) = listener.accept().await.unwrap();
                let bytes = tokio::time::timeout(std::time::Duration::from_secs(3), async {
                    let mut bytes = Vec::new();
                    while !bytes.windows(4).any(|window| window == b"\r\n\r\n") {
                        let mut chunk = [0; 1024];
                        let n = socket.read(&mut chunk).await.unwrap();
                        assert!(n > 0 && bytes.len() + n <= 8192);
                        bytes.extend_from_slice(&chunk[..n]);
                    }
                    bytes
                })
                .await
                .unwrap();
                let request = String::from_utf8_lossy(&bytes).into_owned();
                saved.lock().unwrap().push(request.clone());
                socket
                    .write_all(reply(&request, port).as_bytes())
                    .await
                    .unwrap();
                socket.shutdown().await.unwrap();
            }
        });
        Self {
            url: format!("http://127.0.0.1:{port}"),
            requests,
            task,
        }
    }
}
fn redirect(location: &str) -> String {
    format!(
        "HTTP/1.1 307 Temporary Redirect\r\nLocation: {location}\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
    )
}
async fn fetch(
    url: &str,
    method: http::Method,
) -> Result<serde_json::Value, stremio_core::runtime::EnvError> {
    let env = Environment::new().unwrap();
    let result = env
        .scope(async {
            NativeEnv::fetch(
                http::Request::builder()
                    .method(method)
                    .uri(url)
                    .body(())
                    .unwrap(),
            )
            .await
        })
        .await;
    env.shutdown().await;
    result
}

#[tokio::test]
async fn resource_redirect_reaches_json_without_referrer() {
    let server = Server::start(|request, port| {
        if request.starts_with("GET /configured-secret/") {
            redirect(&format!("http://127.0.0.1:{port}/catalog"))
        } else {
            "HTTP/1.1 200 OK\r\nContent-Length: 11\r\nConnection: close\r\n\r\n{\"value\":7}".into()
        }
    })
    .await;
    assert_eq!(
        fetch(
            &format!("{}/configured-secret/manifest", server.url),
            http::Method::GET
        )
        .await
        .unwrap(),
        serde_json::json!({"value":7})
    );
    let requests = server.requests.lock().unwrap();
    assert_eq!(requests.len(), 2);
    assert!(requests[1].starts_with("GET /catalog "));
    assert!(!requests[1].to_lowercase().contains("referer:"));
}

#[tokio::test]
async fn account_posts_do_not_follow_redirects() {
    let server =
        Server::start(|_, port| redirect(&format!("http://127.0.0.1:{port}/elsewhere"))).await;
    assert!(
        fetch(&format!("{}/login", server.url), http::Method::POST)
            .await
            .is_err()
    );
    assert_eq!(server.requests.lock().unwrap().len(), 1);
}

#[tokio::test]
async fn resource_redirect_loop_is_bounded() {
    let server = Server::start(|_, port| redirect(&format!("http://127.0.0.1:{port}/loop"))).await;
    assert!(
        fetch(&format!("{}/loop", server.url), http::Method::GET)
            .await
            .is_err()
    );
    assert_eq!(
        server.requests.lock().unwrap().len(),
        4,
        "Initial request plus at most three redirects"
    );
}

#[tokio::test]
async fn credentials_and_cross_origin_cleartext_redirects_are_rejected() {
    let destination = Server::start(|_, _| {
        "HTTP/1.1 200 OK\r\nContent-Length: 2\r\nConnection: close\r\n\r\n{}".into()
    })
    .await;
    let target = destination.url.clone();
    let source = Server::start(move |_, _| redirect(&target)).await;
    assert!(fetch(&source.url, http::Method::GET).await.is_err());
    assert!(destination.requests.lock().unwrap().is_empty());
    let source =
        Server::start(|_, port| redirect(&format!("http://user:secret@127.0.0.1:{port}/private")))
            .await;
    assert!(fetch(&source.url, http::Method::GET).await.is_err());
    assert_eq!(source.requests.lock().unwrap().len(), 1);
}
