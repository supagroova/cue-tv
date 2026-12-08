//! Bounded presentation of Core library members; no streams or configured URLs.
use serde::Serialize;
use stremio_core::{
    models::meta_details::Selected,
    types::{
        addon::ResourcePath,
        library::{LibraryBucket, LibraryItem},
    },
};
const PAGE_SIZE: usize = 24;
#[derive(Clone, Debug, Serialize)]
pub struct Item {
    pub poster: Option<String>,
    pub id: String,
    pub kind: String,
    pub name: String,
}
#[derive(Clone, Debug, Serialize)]
pub struct View {
    pub items: Vec<Item>,
    pub offset: usize,
    pub total: usize,
}
#[derive(Clone, Debug, Serialize)]
pub struct Resume {
    pub meta_id: String,
    pub video_id: String,
    pub time: u64,
    pub duration: u64,
}

pub fn continuing_series(library: &LibraryBucket) -> Vec<Resume> {
    let mut entries: Vec<_> = library
        .items
        .values()
        .filter_map(|item| {
            let video_id = item.state.video_id.as_ref()?;
            let time = item.state.time_offset;
            let duration = item.state.duration;
            let valid_id = |id: &str| !id.is_empty() && id.len() <= 512 && !id.chars().any(char::is_control);
            (item.r#type == "series"
                && (!item.removed || item.temp)
                && time > 1
                && time < duration
                && valid_id(&item.id)
                && valid_id(video_id))
                .then_some((item, video_id, time, duration))
        })
        .collect();
    entries.sort_by(|a, b| b.0.mtime.cmp(&a.0.mtime).then_with(|| a.0.id.cmp(&b.0.id)));
    entries.into_iter().take(24).map(|(item, video_id, time, duration)| Resume {
        meta_id: item.id.clone(), video_id: video_id.clone(), time, duration,
    }).collect()
}

fn members(library: &LibraryBucket) -> Vec<&LibraryItem> {
    let mut items: Vec<_> = library
        .items
        .values()
        .filter(|item| {
            !item.removed
                && !item.temp
                && !item.id.is_empty()
                && item.id.len() <= 512
                && !item.r#type.is_empty()
                && item.r#type.len() <= 64
                && !item.id.chars().any(char::is_control)
                && !item.r#type.chars().any(char::is_control)
        })
        .collect();
    items.sort_by(|a, b| (&a.name, &a.r#type, &a.id).cmp(&(&b.name, &b.r#type, &b.id)));
    items
}
pub fn view(library: &LibraryBucket, offset: usize) -> View {
    let items = members(library);
    let total = items.len();
    let offset = offset.min(total.saturating_sub(1) / PAGE_SIZE * PAGE_SIZE);
    View {
        offset,
        total,
        items: items
            .into_iter()
            .skip(offset)
            .take(PAGE_SIZE)
            .map(|item| Item {
                poster: item
                    .poster
                    .as_ref()
                    .and_then(|url| crate::details::artwork(url.as_str())),
                id: item.id.clone(),
                kind: item.r#type.clone(),
                name: item
                    .name
                    .chars()
                    .filter(|c| !c.is_control())
                    .take(256)
                    .collect(),
            })
            .collect(),
    }
}
pub fn selection(library: &LibraryBucket, offset: usize, index: usize) -> Option<Selected> {
    let item = view(library, offset).items.into_iter().nth(index)?;
    Some(Selected {
        meta_path: ResourcePath::without_extra("meta", &item.kind, &item.id),
        stream_path: None,
        guess_stream: false,
    })
}
