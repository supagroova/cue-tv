//! Source choices expose presentation only; configured URLs stay in Core.
use serde::Serialize;
use stremio_core::{
    models::{
        common::{Loadable, ResourceError},
        meta_details::{MetaDetails, Selected},
    },
    types::{addon::ResourcePath, resource::StreamSource},
};

pub fn selection(
    model: &MetaDetails,
    video_offset: usize,
    index: Option<usize>,
) -> Option<Selected> {
    selection_filtered(model, video_offset, index, None)
}
pub fn selection_filtered(
    model: &MetaDetails,
    video_offset: usize,
    index: Option<usize>,
    season: Option<u32>,
) -> Option<Selected> {
    let view = crate::details::view_filtered(model, video_offset, season)?;
    if view.status != "ready" {
        return None;
    }
    let id = match index {
        Some(index) => view.videos.get(index)?.id.clone(),
        None if view.kind == "movie" && view.video_total == 0 => view.id,
        _ => return None,
    };
    let mut selected = model.selected.clone()?;
    selected.stream_path = Some(ResourcePath::without_extra("stream", &view.kind, &id));
    selected.guess_stream = false;
    Some(selected)
}
#[derive(Clone, Debug, Serialize)]
pub struct Item {
    pub addon_index: Option<usize>,
    pub addon_name: Option<String>,
    pub index: usize,
    pub kind: &'static str,
    pub name: Option<String>,
    pub description: Option<String>,
    pub size_bytes: Option<u64>,
}
#[derive(Clone, Debug, Serialize)]
pub struct View {
    pub status: &'static str,
    pub loading: bool,
    pub video_id: String,
    pub items: Vec<Item>,
    pub offset: usize,
    pub total: usize,
    pub supported_total: usize,
    pub provider_failed: bool,
}
fn source_kind(stream: &stremio_core::types::resource::Stream) -> &'static str {
    match &stream.source {
        StreamSource::Torrent { .. } => "torrent",
        StreamSource::Url { url } if url.scheme() == "magnet" => "torrent",
        StreamSource::Url { .. }
            if crate::playback_source::https(stream).is_ok() =>
        {
            "http"
        }
        _ => "unsupported",
    }
}
pub fn view(model: &MetaDetails, offset: usize) -> Option<View> {
    view_with_addons(model, offset, &[])
}
pub fn view_with_addons(
    model: &MetaDetails,
    offset: usize,
    addons: &[stremio_core::types::addon::Descriptor],
) -> Option<View> {
    let selected = model.selected.as_ref()?.stream_path.as_ref()?;
    let pages = || model.meta_streams.iter().chain(&model.streams);
    let streams = || {
        pages()
            .filter_map(|page| Some((page, page.content.as_ref()?.ready()?)))
            .flat_map(|(page, streams)| streams.iter().map(move |stream| (page, stream)))
    };
    let total = streams().count();
    let loading = pages().any(|page| matches!(page.content, None | Some(Loadable::Loading)));
    let successful = pages().any(|page| {
        matches!(
            page.content,
            Some(Loadable::Ready(_)) | Some(Loadable::Err(ResourceError::EmptyContent))
        )
    });
    Some(View {
        status: if total > 0 {
            "ready"
        } else if loading {
            "loading"
        } else if successful {
            "ready"
        } else {
            "failed"
        },
        loading,
        supported_total: streams().filter(|(_, stream)| source_kind(stream) != "unsupported").count(),
        provider_failed: pages().any(|page| {
            matches!(page.content, Some(Loadable::Err(ref error)) if !matches!(error, ResourceError::EmptyContent))
        }),
        video_id: selected.id.clone(),
        offset,
        total,
        items: streams()
            .enumerate()
            .skip(offset)
            .take(24)
            .map(|(index, (page, stream))| {
                let provider = addons
                    .iter()
                    .enumerate()
                    .find(|(_, addon)| addon.transport_url == page.request.base);
                Item {
                    addon_index: provider.map(|(index, _)| index),
                    addon_name: provider.map(|(_, addon)| {
                        addon
                            .manifest
                            .name
                            .chars()
                            .filter(|c| !c.is_control())
                            .take(128)
                            .collect()
                    }),
                    index,
                    kind: source_kind(stream),
                    name: stream
                        .name
                        .as_ref()
                        .map(|text| text.chars().take(128).collect()),
                    description: stream
                        .description
                        .as_ref()
                        .map(|text| text.chars().take(512).collect()),
                    size_bytes: stream.behavior_hints.video_size,
                }
            })
            .collect(),
    })
}

/// Native-only Player selection. Keeps provider requests and private stream data
/// out of presentation snapshots while retaining the exact chosen source.
pub fn player_selection(
    model: &MetaDetails,
    index: usize,
) -> Result<stremio_core::models::player::Selected, &'static str> {
    let selected = model.selected.as_ref().ok_or("invalid_source")?;
    let video = selected.stream_path.as_ref().ok_or("invalid_source")?;
    let meta = model
        .meta_items
        .iter()
        .find(|page| {
            page.request.path.resource == "meta"
                && page.request.path.id == selected.meta_path.id
                && page.request.path.r#type == selected.meta_path.r#type
                && page
                    .content
                    .as_ref()
                    .and_then(|content| content.ready())
                    .is_some_and(|meta| {
                        meta.preview.id == selected.meta_path.id
                            && meta.preview.r#type == selected.meta_path.r#type
                    })
        })
        .ok_or("invalid_source")?;
    let (page, stream) = model
        .meta_streams
        .iter()
        .chain(&model.streams)
        .filter_map(|page| Some((page, page.content.as_ref()?.ready()?)))
        .flat_map(|(page, streams)| streams.iter().map(move |stream| (page, stream)))
        .nth(index)
        .ok_or("invalid_source")?;
    if video.resource != "stream"
        || video.r#type != selected.meta_path.r#type
        || page.request.path.resource != "stream"
        || page.request.path.id != video.id
        || page.request.path.r#type != video.r#type
    {
        return Err("invalid_source");
    }
    Ok(stremio_core::models::player::Selected {
        stream: stream.clone(),
        stream_request: Some(page.request.clone()),
        meta_request: Some(meta.request.clone()),
        // Existing explicit subtitle discovery owns this work and its cancellation.
        subtitles_path: None,
    })
}

pub(crate) fn prepare(
    model: &MetaDetails,
    index: usize,
) -> Result<crate::playback_source::PreparedTorrent, &'static str> {
    let player = player_selection(model, index)?;
    let stream = &player.stream;
    let selected = model.selected.as_ref().ok_or("invalid_source")?;
    let video = selected.stream_path.as_ref().ok_or("invalid_source")?;
    Ok(crate::playback_source::PreparedTorrent {
        playback_token: 0,
        subtitles: crate::subtitles::choices(&stream.subtitles),
        meta_id: selected.meta_path.id.clone(),
        video_id: video.id.clone(),
        kind: selected.meta_path.r#type.clone(),
        torrent: crate::playback_source::torrent(stream)?,
    })
}

pub(crate) fn prepare_https(
    model: &MetaDetails,
    index: usize,
) -> Result<crate::playback_source::PreparedHttps, &'static str> {
    let player = player_selection(model, index)?;
    let stream = &player.stream;
    let selected = model.selected.as_ref().ok_or("invalid_source")?;
    let video = selected.stream_path.as_ref().ok_or("invalid_source")?;
    Ok(crate::playback_source::PreparedHttps {
        playback_token: 0,
        subtitles: crate::subtitles::choices(&stream.subtitles),
        meta_id: selected.meta_path.id.clone(),
        video_id: video.id.clone(),
        kind: selected.meta_path.r#type.clone(),
        https: crate::playback_source::https(stream)?,
    })
}

/// Identifies a feed release selected for the episode currently displayed by Core.
#[derive(serde::Deserialize)]
#[serde(deny_unknown_fields)]
pub struct FeedTorrent {
    pub version: u32,
    pub revision: u64,
    pub source_generation: Option<u64>,
    pub meta_id: String,
    pub video_id: String,
    pub magnet: String,
}

pub(crate) fn prepare_feed(
    model: &MetaDetails,
    source: FeedTorrent,
) -> Result<(stremio_core::models::player::Selected, crate::playback_source::PreparedTorrent), &'static str> {
    if source.version != 1 || source.magnet.len() > 16384 {
        return Err("invalid_source");
    }
    let selected = model.selected.as_ref().ok_or("invalid_source")?;
    let video = selected.stream_path.as_ref().ok_or("invalid_source")?;
    if selected.meta_path.id != source.meta_id
        || selected.meta_path.r#type != "series"
        || video.id != source.video_id
        || video.r#type != "series"
        || video.resource != "stream"
    {
        return Err("stale_sources");
    }
    let meta = model.meta_items.iter().find(|page| {
        page.request.path == selected.meta_path
            && page.content.as_ref().and_then(|content| content.ready()).is_some_and(|meta| {
                meta.preview.id == source.meta_id && meta.preview.r#type == "series"
                    && meta.videos.iter().any(|entry| entry.id == source.video_id)
            })
    }).ok_or("invalid_source")?;
    let url = reqwest::Url::parse(&source.magnet).map_err(|_| "invalid_magnet")?;
    if url.scheme() != "magnet" || url.host_str().is_some() || !url.path().is_empty()
        || url.fragment().is_some() || url.query_pairs().any(|(key, _)| !matches!(key.as_ref(), "xt" | "dn" | "tr"))
        || url.query_pairs().filter(|(key, _)| key == "xt").count() != 1
    {
        return Err("invalid_magnet");
    }
    let stream = serde_json::from_value(serde_json::json!({"url": url.as_str()}))
        .map_err(|_| "invalid_source")?;
    let torrent = crate::playback_source::torrent(&stream)?;
    // Player uses the resource path for video identity. It drops fetch effects.
    let mut stream_request = meta.request.clone();
    stream_request.path = video.clone();
    let selection = stremio_core::models::player::Selected {
        stream,
        stream_request: Some(stream_request),
        meta_request: Some(meta.request.clone()),
        subtitles_path: None,
    };
    Ok((selection, crate::playback_source::PreparedTorrent {
        playback_token: 0,
        subtitles: vec![],
        meta_id: source.meta_id,
        video_id: source.video_id,
        kind: "series".into(),
        torrent,
    }))
}
