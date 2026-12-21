const spotihoeMaxURLBytes = 4096;
const spotihoeEncoder = new TextEncoder();

function spotihoeMatch(href) {
  if (typeof href !== "string" || !href || href.length > spotihoeMaxURLBytes ||
      /[\s\x00-\x1f\x7f-\x9f\\]/.test(href) || spotihoeEncoder.encode(href).length > spotihoeMaxURLBytes) return null;

  // Match the raw authority and path: URL parsing would normalize dot segments before validation.
  const parts = /^https:\/\/(open\.spotify\.com|spotify\.link|spotify\.app\.link)(?::443)?(\/[^?#]*)(\?[^#]*)?(?:#.*)?$/i.exec(href);
  if (!parts) return null;
  const host = parts[1].toLowerCase();
  let path = parts[2];
  let autoOpen = false;
  if (host === "open.spotify.com") {
    if (path.includes("//")) return null;
    if (path.endsWith("/")) path = path.slice(0, -1);
    let segments;
    try {
      segments = path.slice(1).split("/").map(decodeURIComponent);
    } catch {
      return null;
    }
    if (/^intl-[A-Za-z]{2}(?:-[A-Za-z]{2})?$/.test(segments[0])) segments.shift();
    const embed = segments[0] === "embed";
    if (embed) segments.shift();
    if (segments.length !== 2) return null;
    const [root, id] = segments;
    if (root === "user") {
      if (!/^[A-Za-z0-9._~-]{1,255}$/.test(id) || id === "." || id === "..") return null;
    } else {
      if (!/^[A-Za-z0-9]{22}$/.test(id)) return null;
      if (root === "socialsession") {
        if (embed) return null;
      } else {
        if (!/^(track|album|artist|playlist|show|episode)$/.test(root)) return null;
        autoOpen = !embed;
      }
    }
    path = `/${root}/${id}`;
  } else {
    if (!/^\/[A-Za-z0-9_-]+$/.test(path)) return null;
    path += parts[3] || "";
  }
  const destination = `spotihoe://${host}${path}`;
  return spotihoeEncoder.encode(destination).length <= spotihoeMaxURLBytes ? { destination, autoOpen } : null;
}

function spotihoeDestination(href) {
  return spotihoeMatch(href)?.destination ?? null;
}

if (typeof module !== "undefined") {
  module.exports = spotihoeDestination;
  module.exports.spotihoeMatch = spotihoeMatch;
}
