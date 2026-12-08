use serde::Serialize;
use std::collections::HashSet;
use stremio_core::{
    models::{
        catalog_with_filters::{CatalogWithFilters, SelectablePage, Selected},
        common::{Loadable, ResourceError},
        ctx::Ctx,
    },
    types::{
        addon::{ExtraValue, ResourcePath, ResourceRequest},
        resource::MetaItemPreview,
    },
};
pub type Catalog = CatalogWithFilters<MetaItemPreview>;
#[derive(Clone, Debug, Serialize)]
pub struct Choice {
    pub addon_name: String,
    pub searchable: bool,
    pub index: usize,
    pub name: String,
    pub kind: String,
}
#[derive(Clone, Debug, Serialize)]
pub struct Item {
    pub poster: Option<String>,
    pub id: String,
    pub name: String,
    pub kind: String,
}
#[derive(Clone, Debug, Serialize)]
pub struct View {
    pub status: &'static str,
    pub items: Vec<Item>,
    pub has_more: bool,
    pub offset: usize,
}
pub fn choices(ctx: &Ctx, offset: usize) -> (Vec<Choice>, usize, Vec<Choice>) {
    let mut page = Vec::new();
    let mut targets = Vec::new();
    let mut search_kinds = HashSet::new();
    let mut total = 0;
    for (index, (catalog, addon_name)) in ctx
        .profile
        .addons
        .iter()
        .flat_map(|addon| {
            addon
                .manifest
                .catalogs
                .iter()
                .map(move |catalog| (catalog, &addon.manifest.name))
        })
        .enumerate()
    {
        total += 1;
        let in_page = index >= offset && index - offset < 16;
        let searchable = catalog.are_extra_names_supported(&["search".into()]);
        let kind = match catalog.r#type.as_str() {
            "movie" => "movie",
            "series" => "series",
            _ => "other",
        };
        let search_target = searchable && search_kinds.insert(kind);
        if in_page || search_target {
            let choice = Choice {
                addon_name: addon_name.chars().take(128).collect(),
                searchable,
                index,
                name: catalog
                    .name
                    .as_deref()
                    .unwrap_or(&catalog.id)
                    .chars()
                    .take(128)
                    .collect(),
                kind: catalog.r#type.chars().take(32).collect(),
            };
            if search_target {
                targets.push(choice.clone());
            }
            if in_page {
                page.push(choice);
            }
        }
    }
    (page, total, targets)
}
pub fn selection(ctx: &Ctx, index: usize) -> Option<Selected> {
    selection_with_search(ctx, index, None)
}
pub fn selection_with_search(ctx: &Ctx, index: usize, query: Option<&str>) -> Option<Selected> {
    let (addon, catalog) = ctx
        .profile
        .addons
        .iter()
        .flat_map(|addon| {
            addon
                .manifest
                .catalogs
                .iter()
                .map(move |catalog| (addon, catalog))
        })
        .nth(index)?;
    let extra = query
        .map(|query| {
            vec![ExtraValue {
                name: "search".into(),
                value: query.into(),
            }]
        })
        .unwrap_or_default();
    if !catalog.is_extra_supported(&extra) {
        return None;
    }
    Some(Selected {
        request: ResourceRequest::new(
            addon.transport_url.clone(),
            ResourcePath::with_extra("catalog", &catalog.r#type, &catalog.id, &extra),
        ),
    })
}
fn valid_items(catalog: &Catalog) -> impl Iterator<Item = &MetaItemPreview> {
    // Deduplicate the presentation only: Core needs raw page lengths for remote skip.
    let mut seen = HashSet::new();
    catalog
        .catalog
        .iter()
        .flat_map(|page| {
            page.content
                .as_ref()
                .and_then(|content| content.ready())
                .into_iter()
                .flatten()
        })
        .filter(|item| item.id.len() <= 512 && item.r#type.len() <= 64)
        .filter(move |item| seen.insert((item.r#type.as_str(), item.id.as_str())))
}
pub fn loaded_count(catalog: &Catalog) -> usize {
    valid_items(catalog).count()
}
pub fn view(catalog: &Catalog, offset: usize) -> Option<View> {
    catalog.selected.as_ref()?;
    let tail = catalog.catalog.last()?;
    let total = loaded_count(catalog);
    let status = if offset < total {
        "ready"
    } else {
        match &tail.content {
            None | Some(Loadable::Loading) => "loading",
            Some(Loadable::Err(ResourceError::EmptyContent)) | Some(Loadable::Ready(_)) => "ready",
            Some(Loadable::Err(_)) => "failed",
        }
    };
    let items: Vec<_> = valid_items(catalog)
        .skip(offset)
        .take(24)
        .map(|item| Item {
            poster: item
                .poster
                .as_ref()
                .and_then(|url| crate::details::artwork(url.as_str())),
            id: item.id.clone(),
            name: item.name.chars().take(128).collect(),
            kind: item.r#type.clone(),
        })
        .collect();
    Some(View {
        status,
        has_more: offset.saturating_add(items.len()) < total
            || catalog.selectable.next_page.is_some(),
        items,
        offset,
    })
}

/// Re-arm Core's next-page action with the failed request, preserving earlier pages.
/// EmptyContent is the terminal page, not a retryable failure.
pub fn prepare_retry(catalog: &mut Catalog) {
    let failed = catalog.catalog.last().is_some_and(|page| {
        matches!(&page.content, Some(Loadable::Err(error)) if !matches!(error, ResourceError::EmptyContent))
    });
    if failed {
        let page = catalog.catalog.pop().expect("failed tail exists");
        catalog.selectable.next_page = Some(SelectablePage {
            request: page.request,
        });
    }
}
