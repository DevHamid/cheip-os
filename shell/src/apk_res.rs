//! The name and the icon of an APK as Android finds them: through the
//! resource table, not by the file's name (new APKs have files called
//! res/a7.webp and a label that is only a number). Reads just what those two
//! need: the table, the binary XML of drawables, vector icons as SVG.

use crate::apk::{string_pool, u16_at, u32_at};
use std::collections::HashMap;
use std::io::{Read, Seek};

/// An icon on its way to a file
pub enum Icon {
    Bitmap(image::DynamicImage),
    Svg(String),
}

#[derive(Clone, Copy)]
struct Found {
    lang: [u8; 2],
    density: u16,
    night: bool,
    kind: u8,
    data: u32,
}

pub struct Table<'a> {
    b: &'a [u8],
    strings: Vec<String>,
    /// (package << 8 | type) and where its chunks are
    types: HashMap<u16, Vec<usize>>,
}

const REFERENCE: u8 = 1;
const STRING: u8 = 3;

impl<'a> Table<'a> {
    pub fn new(b: &'a [u8]) -> Option<Self> {
        if u16_at(b, 0)? != 2 {
            return None;
        }
        let mut t = Table { b, strings: Vec::new(), types: HashMap::new() };
        let mut at = u16_at(b, 2)? as usize;
        while let (Some(kind), Some(head), Some(size)) = (u16_at(b, at), u16_at(b, at + 2), u32_at(b, at + 4)) {
            let size = size as usize;
            if size < 8 {
                break;
            }
            if kind == 1 && t.strings.is_empty() {
                t.strings = string_pool(b, at)?;
            } else if kind == 0x200 {
                let pkg = u32_at(b, at + 8)? as u16 & 0xff;
                let mut p = at + head as usize;
                while p + 8 <= (at + size).min(b.len()) {
                    let n = u32_at(b, p + 4)? as usize;
                    if n < 8 {
                        break;
                    }
                    if u16_at(b, p)? == 0x201 {
                        t.types.entry(pkg << 8 | *b.get(p + 8)? as u16).or_default().push(p);
                    }
                    p += n;
                }
            }
            at += size;
        }
        Some(t)
    }

    fn entry(&self, chunk: usize, index: usize) -> Option<Found> {
        let b = self.b;
        let flags = *b.get(chunk + 9)?;
        let count = u32_at(b, chunk + 12)? as usize;
        let offs = chunk + u16_at(b, chunk + 2)? as usize;
        let off = if flags & 1 != 0 {
            (0..count).find(|i| u16_at(b, offs + i * 4) == Some(index as u16)).and_then(|i| u16_at(b, offs + i * 4 + 2))? as usize * 4
        } else if index >= count {
            return None;
        } else if flags & 2 != 0 {
            u16_at(b, offs + index * 2).filter(|o| *o != 0xffff)? as usize * 4
        } else {
            u32_at(b, offs + index * 4).filter(|o| *o != u32::MAX)? as usize
        };
        let e = chunk + u32_at(b, chunk + 16)? as usize + off;
        let ef = u16_at(b, e + 2)?;
        let (kind, data) = if ef & 8 != 0 {
            ((ef >> 8) as u8, u32_at(b, e + 4)?)
        } else if ef & 1 != 0 {
            return None;
        } else {
            let v = e + u16_at(b, e)? as usize;
            (*b.get(v + 3)?, u32_at(b, v + 4)?)
        };
        let c = chunk + 20;
        let long = u32_at(b, c)? >= 32;
        Some(Found {
            lang: [*b.get(c + 8)?, *b.get(c + 9)?],
            density: u16_at(b, c + 14)?,
            night: long && b.get(c + 29).is_some_and(|m| m & 0x30 == 0x20),
            kind,
            data,
        })
    }

    /// Every version of a resource, references followed
    fn all(&self, id: u32, depth: u8) -> Vec<Found> {
        let mut out = Vec::new();
        for c in self.types.get(&((id >> 16) as u16)).into_iter().flatten() {
            match self.entry(*c, (id & 0xffff) as usize) {
                Some(f) if f.kind == REFERENCE && depth < 6 => out.extend(self.all(f.data, depth + 1)),
                Some(f) => out.push(f),
                None => {}
            }
        }
        out
    }

    /// A text in the phone's language, else in the app's own
    pub fn text(&self, id: u32, lang: &str) -> Option<String> {
        let want = lang.as_bytes();
        let v = self.all(id, 0);
        let of = |f: &&Found| f.kind == STRING;
        let f = v.iter().filter(of).find(|f| want.len() >= 2 && f.lang == [want[0], want[1]]).or_else(|| v.iter().filter(of).find(|f| f.lang == [0, 0])).or_else(|| v.iter().find(of))?;
        self.strings.get(f.data as usize).filter(|s| !s.trim().is_empty()).cloned()
    }

    /// The files of a drawable, the best first: (path, is it a picture)
    fn files(&self, id: u32) -> Vec<(String, bool)> {
        let mut v: Vec<(i32, String, bool)> = self
            .all(id, 0)
            .iter()
            .filter(|f| f.kind == STRING)
            .filter_map(|f| {
                let n = self.strings.get(f.data as usize)?.clone();
                let low = n.to_lowercase();
                let xml = low.ends_with(".xml");
                if low.ends_with(".9.png") {
                    return None;
                }
                let d = if f.density >= 0xfffe { 0 } else { f.density as i32 };
                Some((if xml { 0 } else { 1000 + d } - if f.night { 5000 } else { 0 }, n, !xml))
            })
            .collect();
        v.sort_by_key(|x| -x.0);
        v.into_iter().map(|x| (x.1, x.2)).collect()
    }

    fn colour(&self, kind: u8, data: u32) -> Option<u32> {
        match kind {
            // #rgb and #rrggbb come with their alpha already full
            0x1c..=0x1f => Some(data),
            REFERENCE => {
                let v = self.all(data, 0);
                v.iter().filter(|f| (0x1c..=0x1f).contains(&f.kind)).min_by_key(|f| f.night).map(|f| f.data).or_else(|| system_colour(data))
            }
            _ => None,
        }
    }
}

/// The few of Android's own colours icons are drawn with
fn system_colour(id: u32) -> Option<u32> {
    match id {
        0x0106000b => Some(0xffff_ffff),
        0x0106000c => Some(0xff00_0000),
        0x0106000d => Some(0),
        _ => None,
    }
}

pub struct Node {
    pub depth: usize,
    pub tag: String,
    /// name, type, value, and the text when it is one
    pub attrs: Vec<(String, u8, u32, String)>,
}

impl Node {
    fn get(&self, name: &str) -> Option<&(String, u8, u32, String)> {
        self.attrs.iter().find(|a| a.0 == name)
    }
    fn num(&self, name: &str) -> Option<f32> {
        let a = self.get(name)?;
        match a.1 {
            4 => Some(f32::from_bits(a.2)),
            5 => {
                // a size: 24 bits of number, where its point is, its unit
                let m = (a.2 as i32 >> 8) as f32;
                Some(m * [1.0, 1.0 / 128.0, 1.0 / 32768.0, 1.0 / 8388608.0][(a.2 >> 4 & 3) as usize])
            }
            0x10 | 0x11 => Some(a.2 as i32 as f32),
            _ => a.3.parse().ok(),
        }
    }
}

/// The names of the attributes by number: builds that save space drop them
fn attr_name(id: u32) -> &'static str {
    match id {
        0x0101_0001 => "label",
        0x0101_0002 => "icon",
        0x0101_0119 => "src",
        0x0101_0199 => "drawable",
        0x0101_01a5 => "color",
        0x0101_019d => "startColor",
        0x0101_0402 => "viewportWidth",
        0x0101_0403 => "viewportHeight",
        0x0101_0404 => "fillColor",
        0x0101_0405 => "pathData",
        0x0101_0406 => "strokeColor",
        0x0101_0407 => "strokeWidth",
        0x0101_04cc => "fillAlpha",
        0x0101_051e => "fillType",
        0x0101_052c => "roundIcon",
        0x0101_01b5 => "pivotX",
        0x0101_01b6 => "pivotY",
        0x0101_0324 => "scaleX",
        0x0101_0325 => "scaleY",
        0x0101_0326 => "rotation",
        0x0101_045a => "translateX",
        0x0101_045b => "translateY",
        _ => "",
    }
}

/// Android's binary XML as a flat list of elements
pub fn xml(b: &[u8]) -> Option<Vec<Node>> {
    if u16_at(b, 0)? != 3 {
        return None;
    }
    let (mut at, mut depth) = (u16_at(b, 2)? as usize, 0usize);
    let (mut strings, mut ids, mut out) = (Vec::new(), Vec::new(), Vec::new());
    while at + 8 <= b.len() {
        let (kind, head, size) = (u16_at(b, at)?, u16_at(b, at + 2)? as usize, u32_at(b, at + 4)? as usize);
        if size < 8 {
            break;
        }
        let s = |i: u32| strings.get(i as usize).cloned().unwrap_or_default();
        match kind {
            1 => strings = string_pool(b, at)?,
            0x180 => ids = (at + head..at + size).step_by(4).filter_map(|p| u32_at(b, p)).collect::<Vec<u32>>(),
            0x102 => {
                let (first, each, count) = (u16_at(b, at + 24)? as usize, u16_at(b, at + 26)? as usize, u16_at(b, at + 28)? as usize);
                let mut attrs = Vec::new();
                for k in 0..count {
                    let a = at + 16 + first + k * each.max(20);
                    let ni = u32_at(b, a + 4)?;
                    let known = ids.get(ni as usize).map(|i| attr_name(*i)).unwrap_or("");
                    let (raw, t, data) = (u32_at(b, a + 8)?, *b.get(a + 15)?, u32_at(b, a + 16)?);
                    let text = if raw != u32::MAX { s(raw) } else if t == STRING { s(data) } else { String::new() };
                    attrs.push((if known.is_empty() { s(ni) } else { known.to_string() }, t, data, text));
                }
                out.push(Node { depth, tag: s(u32_at(b, at + 20)?), attrs });
                depth += 1;
            }
            0x103 => depth = depth.saturating_sub(1),
            _ => {}
        }
        at += size;
    }
    Some(out)
}

/// One layer of an icon
enum Layer {
    Colour(u32),
    Bitmap(image::DynamicImage),
    /// what goes inside <svg>, and its width and height
    Vector(String, f32, f32),
    /// background and foreground of an adaptive icon
    Two(Option<Box<Layer>>, Option<Box<Layer>>),
}

pub struct Source<'a, 'b, R: Read + Seek> {
    pub zip: &'b mut zip::ZipArchive<R>,
    pub table: &'b Table<'a>,
}

impl<R: Read + Seek> Source<'_, '_, R> {
    fn file(&mut self, name: &str) -> Option<Vec<u8>> {
        let mut v = Vec::new();
        self.zip.by_name(name).ok()?.take(4 << 20).read_to_end(&mut v).ok()?;
        Some(v)
    }

    fn layer(&mut self, kind: u8, data: u32, depth: u8) -> Option<Layer> {
        if depth > 6 {
            return None;
        }
        if let Some(c) = self.table.colour(kind, data) {
            return Some(Layer::Colour(c));
        }
        if kind != REFERENCE {
            return None;
        }
        for (name, picture) in self.table.files(data) {
            let Some(b) = self.file(&name) else { continue };
            let l = if picture {
                image::load_from_memory(&b).ok().filter(|i| i.width() <= 2048 && i.height() <= 2048).map(Layer::Bitmap)
            } else {
                xml(&b).and_then(|n| self.drawable(&n, depth + 1))
            };
            if l.is_some() {
                return l;
            }
        }
        None
    }

    fn drawable(&mut self, nodes: &[Node], depth: u8) -> Option<Layer> {
        let top = nodes.first()?;
        match top.tag.as_str() {
            "adaptive-icon" => {
                let mut part = |want: &str| {
                    let i = nodes.iter().position(|n| n.depth == 1 && n.tag == want)?;
                    if let Some(a) = nodes[i].get("drawable") {
                        return self.layer(a.1, a.2, depth).map(Box::new);
                    }
                    let end = nodes[i + 1..].iter().position(|n| n.depth <= 1).map(|e| i + 1 + e).unwrap_or(nodes.len());
                    self.drawable(&nodes[i + 1..end], depth + 1).map(Box::new)
                };
                let (b, f) = (part("background"), part("foreground"));
                (b.is_some() || f.is_some()).then_some(Layer::Two(b, f))
            }
            "vector" => self.vector(nodes, depth),
            "shape" => nodes.iter().find_map(|n| n.get("color").or_else(|| n.get("startColor"))).and_then(|a| self.table.colour(a.1, a.2)).map(Layer::Colour),
            // a wrapper (inset, bitmap, layer-list): what it holds
            _ => {
                let a = nodes.iter().find_map(|n| n.get("drawable").or_else(|| n.get("src"))).map(|a| (a.1, a.2));
                match a {
                    Some((k, d)) => self.layer(k, d, depth),
                    None => nodes.iter().position(|n| n.depth > top.depth && matches!(n.tag.as_str(), "vector" | "shape")).and_then(|i| self.drawable(&nodes[i..], depth + 1)),
                }
            }
        }
    }

    /// A fill or a stroke: a colour, or the first one of a gradient
    fn paint(&mut self, a: Option<(u8, u32)>) -> Option<u32> {
        let (k, d) = a?;
        self.table.colour(k, d).or_else(|| {
            let name = self.table.files(d).into_iter().find(|f| !f.1)?.0;
            let n = xml(&self.file(&name)?)?;
            n.iter().find_map(|n| n.get("startColor").or_else(|| n.get("color"))).and_then(|a| self.table.colour(a.1, a.2))
        })
    }

    fn vector(&mut self, nodes: &[Node], _depth: u8) -> Option<Layer> {
        let top = nodes.first()?;
        let (w, h) = (top.num("viewportWidth")?, top.num("viewportHeight")?);
        if !(w > 0.0 && h > 0.0) {
            return None;
        }
        let (mut out, mut open) = (String::new(), Vec::new());
        for n in nodes.iter().skip(1) {
            if n.depth <= top.depth {
                break;
            }
            while open.last().is_some_and(|d| *d >= n.depth) {
                open.pop();
                out.push_str("</g>");
            }
            let v = |k: &str, d: f32| n.num(k).unwrap_or(d);
            match n.tag.as_str() {
                "group" => {
                    let (px, py) = (v("pivotX", 0.0), v("pivotY", 0.0));
                    out.push_str(&format!(
                        "<g transform=\"translate({} {}) rotate({}) scale({} {}) translate({} {})\">",
                        px + v("translateX", 0.0), py + v("translateY", 0.0), v("rotation", 0.0), v("scaleX", 1.0), v("scaleY", 1.0), -px, -py
                    ));
                    open.push(n.depth);
                }
                "path" => {
                    let Some(p) = n.get("pathData") else { continue };
                    let d = if p.3.is_empty() && p.1 == REFERENCE { self.table.text(p.2, "").unwrap_or_default() } else { p.3.clone() };
                    // it goes in a file others read: drawing letters and numbers only
                    if d.is_empty() || !d.chars().all(|c| c.is_ascii_alphanumeric() || " ,.-+\n\t\r".contains(c)) {
                        continue;
                    }
                    let fill = self.paint(n.get("fillColor").map(|a| (a.1, a.2)));
                    let line = self.paint(n.get("strokeColor").map(|a| (a.1, a.2)));
                    let css = |c: u32| format!("#{:06x}", c & 0xff_ffff);
                    let alpha = |c: u32| (c >> 24) as f32 / 255.0;
                    out.push_str(&format!("<path d=\"{d}\" "));
                    match fill {
                        Some(c) => out.push_str(&format!("fill=\"{}\" fill-opacity=\"{}\" ", css(c), alpha(c) * v("fillAlpha", 1.0))),
                        None => out.push_str("fill=\"none\" "),
                    }
                    if n.num("fillType") == Some(1.0) {
                        out.push_str("fill-rule=\"evenodd\" ");
                    }
                    if let Some(c) = line {
                        out.push_str(&format!("stroke=\"{}\" stroke-opacity=\"{}\" stroke-width=\"{}\" ", css(c), alpha(c), v("strokeWidth", 0.0)));
                    }
                    out.push_str("/>");
                }
                _ => {}
            }
        }
        out.push_str(&"</g>".repeat(open.len()));
        out.contains("<path").then_some(Layer::Vector(out, w, h))
    }

    pub fn icon(&mut self, id: u32) -> Option<Icon> {
        let l = self.layer(REFERENCE, id, 0)?;
        finish(l)
    }
}

/// About what colour a layer is, for one that cannot be put in the other's kind
fn mean(l: &Layer) -> u32 {
    match l {
        Layer::Colour(c) => *c,
        Layer::Bitmap(i) => {
            let p = i.thumbnail_exact(1, 1).to_rgba8().get_pixel(0, 0).0;
            0xff00_0000 | (p[0] as u32) << 16 | (p[1] as u32) << 8 | p[2] as u32
        }
        Layer::Vector(s, ..) => s.split("fill=\"#").nth(1).and_then(|x| u32::from_str_radix(x.get(..6)?, 16).ok()).map(|c| c | 0xff00_0000).unwrap_or(u32::MAX),
        Layer::Two(b, f) => b.as_ref().or(f.as_ref()).map(|l| mean(l)).unwrap_or(u32::MAX),
    }
}

fn finish(l: Layer) -> Option<Icon> {
    match l {
        Layer::Colour(_) => None,
        Layer::Bitmap(i) => (i.width() >= 24 && i.height() >= 24).then(|| Icon::Bitmap(i.thumbnail(192, 192))),
        Layer::Vector(s, w, h) => Some(Icon::Svg(format!("<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"192\" height=\"192\" viewBox=\"0 0 {w} {h}\">{s}</svg>"))),
        // the launcher shows the middle two thirds of an adaptive icon
        Layer::Two(b, f) => match (b.map(|b| *b), f.map(|f| *f)) {
            (Some(b), Some(Layer::Bitmap(f))) => {
                let mut base = match b {
                    Layer::Bitmap(b) => b.resize_exact(288, 288, image::imageops::FilterType::Triangle).to_rgba8(),
                    other => {
                        let c = mean(&other);
                        image::RgbaImage::from_pixel(288, 288, image::Rgba([(c >> 16) as u8, (c >> 8) as u8, c as u8, 255]))
                    }
                };
                image::imageops::overlay(&mut base, &f.resize_exact(288, 288, image::imageops::FilterType::Triangle).to_rgba8(), 0, 0);
                Some(Icon::Bitmap(image::DynamicImage::ImageRgba8(base).crop_imm(48, 48, 192, 192)))
            }
            (b, Some(Layer::Vector(s, w, h))) => {
                let behind = match &b {
                    Some(Layer::Vector(s, w, h)) => format!("<g transform=\"scale({} {})\">{s}</g>", 108.0 / w, 108.0 / h),
                    Some(o) => format!("<rect width=\"108\" height=\"108\" fill=\"#{:06x}\"/>", mean(o) & 0xff_ffff),
                    None => String::new(),
                };
                Some(Icon::Svg(format!(
                    "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"192\" height=\"192\" viewBox=\"18 18 72 72\">{behind}<g transform=\"scale({} {})\">{s}</g></svg>",
                    108.0 / w, 108.0 / h
                )))
            }
            (None, Some(f)) => finish(f),
            (Some(b), _) => finish(b),
            (None, None) => None,
        },
    }
}

/// The application's label and icon: the numbers its manifest gives
pub fn ids(manifest: &[u8]) -> (Option<u32>, Option<u32>) {
    let Some(n) = xml(manifest) else { return (None, None) };
    let Some(a) = n.iter().find(|n| n.tag == "application") else { return (None, None) };
    let id = |k: &str| a.get(k).filter(|x| x.1 == REFERENCE && x.2 != 0).map(|x| x.2);
    (id("label"), id("icon").or_else(|| id("roundIcon")))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn broken_files_are_no_icon() {
        assert!(Table::new(b"").is_none());
        assert!(Table::new(&[2, 0, 12, 0, 255, 255, 0, 0, 1, 0, 0, 0]).is_some_and(|t| t.files(0x7f010000).is_empty()));
        assert!(xml(&[3, 0, 8, 0]).is_none_or(|n| n.is_empty()));
        assert_eq!(ids(&[0; 40]), (None, None));
    }

    #[test]
    fn adaptive_icon_of_two_colours() {
        let f = Layer::Vector("<path d=\"M0 0h24v24z\" fill=\"#ff0000\"/>".into(), 24.0, 24.0);
        let Some(Icon::Svg(s)) = finish(Layer::Two(Some(Box::new(Layer::Colour(0xff00ff00))), Some(Box::new(f)))) else { panic!() };
        assert!(s.contains("#00ff00") && s.contains("scale(4.5 4.5)"));
    }

    /// CHEIP_APKS=folder cargo test real_apks -- --nocapture
    #[test]
    fn real_apks() {
        let Some(d) = std::env::var_os("CHEIP_APKS") else { return };
        for e in std::fs::read_dir(d).unwrap().flatten().filter(|e| e.path().extension().is_some_and(|x| x == "apk")) {
            let r = crate::apk::read(&e.path());
            let i = crate::apk::icon(&e.path());
            println!("{:?}: {:?} {}", e.file_name(), r.map(|r| (r.package, r.label)), match i {
                Some(Icon::Bitmap(b)) => format!("{}x{}", b.width(), b.height()),
                Some(Icon::Svg(s)) => { let _ = std::fs::write(e.path().with_extension("svg"), &s); format!("svg {}", s.len()) }
                None => "NO ICON".into(),
            });
        }
    }
}
