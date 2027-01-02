#!/usr/bin/env node
// Composes the App Store images, the Open Graph image, the landing hero and the contact
// sheet from the raw captures in raw/. No dependencies: it writes one HTML page per image
// and lets headless Chrome draw it at the exact pixel size.
//
//   node docs/app-store/compose.mjs            every image
//   node docs/app-store/compose.mjs iphone     only the names that contain "iphone"
//                                              (iphone-6.3/ is made along with iphone/,
//                                              so filter on "iphone", not "iphone-6.3")
//
// Needs Google Chrome (CHROME=/path/to/chrome overrides) and ImageMagick's `magick`.
// The style is Pulse (DESIGN.md): the matte ground, ink, hairlines, no shadows or
// gradients. Type is Geist and Geist Mono (fonts/, SIL Open Font License), because
// Apple's system fonts are not licensed for marketing images.
import { execFileSync } from "node:child_process";
import { existsSync, mkdirSync, mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const here = dirname(fileURLToPath(import.meta.url));
const chrome = process.env.CHROME || "google-chrome";
const only = process.argv[2];

// DESIGN.md, dark appearance.
const ground = "#0B0B0C";
const ink = "#EDEDEA";
const secondary = "#A6A6A2";
const rule = "#3A3A3C";

const captions = {
  today: "Today’s session, already planned.",
  session: "One tap. Play until it says that’s it.",
  notes: "See which notes you rush and which you drag.",
  notesMac: "Your last take, note by note.",
  next: "What tempo next, and why.",
  wheel: "Your drumming, all round.",
  helps: "Know what helps a good day.",
  insights: "Your balance, and what helps a good day.",
  lock: "The session, on your Lock Screen.",
  light: "Paper by day. Matte black at night.",
  dial: "Dial in the tempo and the subdivision.",
};

// name, raw capture, caption. The order is the order on the store page.
const sets = {
  iphone: {
    width: 1320, height: 2868,
    shots: [
      ["01-today", "01-today", captions.today],
      ["02-session", "02-session", captions.session],
      ["03-notes", "03-notes", captions.notes],
      ["04-next", "04-next", captions.next],
      ["05-wheel", "05-wheel", captions.wheel],
      ["06-what-helps", "06-what-helps", captions.helps],
      ["07-lock-screen", "07-lock-screen", captions.lock],
      ["08-tempo-dial", "08-tempo-dial", captions.dial],
    ],
  },
  ipad: {
    width: 2752, height: 2064,
    shots: [
      ["01-today", "01-today", captions.today],
      ["02-session", "02-session", captions.session],
      ["03-notes", "03-notes", captions.notes],
      ["04-next", "04-next", captions.next],
      ["05-insights", "05-insights", captions.insights],
      ["06-tempo-dial", "06-tempo-dial", captions.dial],
    ],
  },
  mac: {
    width: 2880, height: 1800,
    shots: [
      ["01-today", "01-today", captions.today],
      ["02-session", "02-session", captions.session],
      ["03-notes", "03-notes", captions.notesMac],
      ["04-insights", "04-insights", captions.insights],
      ["05-light", "05-light", captions.light],
      ["06-tempo-dial", "06-tempo-dial", captions.dial],
    ],
  },
};

const fonts = `
@font-face { font-family: Geist; src: url("file://${here}/fonts/Geist-Variable.ttf"); font-weight: 100 900; }
@font-face { font-family: "Geist Mono"; src: url("file://${here}/fonts/GeistMono-Variable.ttf"); font-weight: 100 900; }
* { margin: 0; padding: 0; box-sizing: border-box; }
html, body { background: ${ground}; color: ${ink}; overflow: hidden;
  font-family: Geist, sans-serif; -webkit-font-smoothing: antialiased; }
h1 { font-weight: 600; letter-spacing: -0.025em; line-height: 1.04; text-wrap: balance; }
`;

const raw = (device, name) => `file://${here}/raw/${device}/${name}.png`;

// A plain frame: the screen with rounded corners inside one hairline. No device is
// drawn, so no maker's bezel or mark is used.
const phone = (src, width, extra = "") => `
<div style="width:${width}px; padding:${Math.round(width * 0.014)}px; border:${Math.max(2, Math.round(width * 0.003))}px solid ${rule};
  border-radius:${Math.round(width * 0.135)}px; ${extra}">
  <img src="${src}" style="display:block; width:100%; border-radius:${Math.round(width * 0.122)}px">
</div>`;

const tablet = (src, width, extra = "") => `
<div style="width:${width}px; padding:${Math.round(width * 0.008)}px; border:${Math.max(2, Math.round(width * 0.0015))}px solid ${rule};
  border-radius:${Math.round(width * 0.03)}px; ${extra}">
  <img src="${src}" style="display:block; width:100%; border-radius:${Math.round(width * 0.023)}px">
</div>`;

// The Mac capture is the window itself, with its own corners and edge.
const macWindow = (src, width, extra = "") => `
<img src="${src}" style="display:block; width:${width}px; outline:${Math.max(1, Math.round(width * 0.0008))}px solid ${rule};
  outline-offset:-1px; border-radius:${Math.round(width * 0.0085)}px; ${extra}">`;

// The four lines of the app icon (docs/design/app-icon.svg), as a mark.
const pulseMark = (width) => `
<svg viewBox="130 160 764 650" width="${width}" fill="none" stroke="${ink}" stroke-linejoin="round" stroke-linecap="round">
  <path stroke-opacity=".45" stroke-width="16" d="M150 330H285L331 180 377 330H647L693 240 739 330H874"/>
  <path stroke-opacity=".6" stroke-width="16" d="M150 480H194.500L240.500 360 286.500 480H375.500L421.500 408 467.500 480H556.500L602.500 360 648.500 480H737.500L783.500 408 829.500 480H874"/>
  <path stroke-opacity=".75" stroke-width="16" d="M150 630H169.900L195.200 546 220.600 630H260.400L285.800 579.600 311.100 630H350.900L376.200 546 401.600 630H441.400L466.800 579.600 492.100 630H531.900L557.200 546 582.600 630H622.400L647.800 579.600 673.100 630H712.900L738.200 546 763.600 630H803.400L828.800 579.600 854.100 630H874"/>
  <path stroke-width="26" d="M150 780H194.500L240.500 610 286.500 780H375.500L421.500 686.500 467.500 780H556.500L602.500 686.500 648.500 780H737.500L783.500 686.500 829.500 780H874"/>
</svg>`;

function storePage(device, shot, caption) {
  const src = raw(device, shot);
  if (device === "iphone") {
    return `<body style="width:1320px; height:2868px">
      <h1 style="position:absolute; left:104px; right:104px; top:168px; font-size:132px">${caption}</h1>
      <div style="position:absolute; left:170px; top:650px">${phone(src, 980)}</div>
    </body>`;
  }
  // Landscape: the whole screen is shown, and the caption sits on its top edge however
  // many lines it takes.
  const [canvas, height, width, top, size, frame] = device === "ipad"
    ? [2752, 2064, 2000, 476, 124, tablet] : [2880, 1800, 2200, 384, 112, macWindow];
  const left = Math.round((canvas - width) / 2);
  return `<body style="width:${canvas}px; height:${height}px">
    <div style="position:absolute; left:${left}px; width:${width}px; top:0; height:${top - Math.round(size * 0.62)}px; display:flex; align-items:flex-end">
      <h1 style="font-size:${size}px">${caption}</h1></div>
    <div style="position:absolute; left:${left}px; top:${top}px">${frame(src, width)}</div>
  </body>`;
}

const extras = {
  // Open Graph, 1200 x 630.
  "landing/og-image": [1200, 630, `<body style="width:1200px; height:630px">
    <div style="position:absolute; left:72px; top:72px">${pulseMark(92)}</div>
    <h1 style="position:absolute; left:72px; top:226px; width:560px; font-size:76px">A practice coach for drummers.</h1>
    <p style="position:absolute; left:72px; bottom:72px; font:500 26px 'Geist Mono'; letter-spacing:.04em; color:${secondary}">Tava · iPhone, iPad and Mac</p>
    <div style="position:absolute; left:700px; top:64px">${phone(raw("iphone", "01-today"), 400)}</div>
  </body>`],
  // The landing page's hero: the Mac desk with the session on an iPhone. No words, so
  // the page can set its own.
  "landing/hero": [2880, 1620, `<body style="width:2880px; height:1620px">
    <div style="position:absolute; left:120px; top:150px">${macWindow(raw("mac", "01-today"), 2112)}</div>
    <div style="position:absolute; left:2010px; top:230px; background:${ground}; border-radius:92px">${phone(raw("iphone", "02-session"), 680)}</div>
  </body>`],
  "landing/icon-mark": [1200, 1200, `<body style="width:1200px; height:1200px; display:grid; place-items:center">${pulseMark(760)}</body>`],
};

// Framed screens without a caption, for the landing page.
for (const name of ["01-today", "02-session", "03-notes", "05-wheel"]) {
  extras[`landing/framed-iphone-${name}`] = [1200, 2480, `<body style="width:1200px; height:2480px">
    <div style="position:absolute; left:80px; top:80px">${phone(raw("iphone", name), 1040)}</div></body>`];
}
extras["landing/framed-ipad-02-session"] = [2560, 2000, `<body style="width:2560px; height:2000px">
  <div style="position:absolute; left:80px; top:80px">${tablet(raw("ipad", "02-session"), 2400)}</div></body>`];
extras["landing/framed-mac-01-today"] = [2720, 1760, `<body style="width:2720px; height:1760px">
  <div style="position:absolute; left:80px; top:80px">${macWindow(raw("mac", "01-today"), 2560)}</div></body>`];

const work = mkdtempSync(join(tmpdir(), "tava-compose-"));
const made = [];

function render(name, width, height, body) {
  if (only && !name.includes(only)) return;
  const out = join(here, `${name}.png`);
  mkdirSync(dirname(out), { recursive: true });
  const page = join(work, `${name.replaceAll("/", "-")}.html`);
  writeFileSync(page, `<!doctype html><meta charset="utf-8"><style>${fonts}</style>${body}`);
  execFileSync(chrome, ["--headless=new", "--hide-scrollbars", "--force-device-scale-factor=1",
    `--window-size=${width},${height}`, `--screenshot=${out}`, "--virtual-time-budget=3000",
    "--allow-file-access-from-files", `file://${page}`], { stdio: "ignore" });
  // App Store Connect refuses an alpha channel.
  execFileSync("magick", [out, "-background", ground, "-alpha", "remove", "-alpha", "off", "-strip",
    "-define", "png:color-type=2", out]);
  const size = execFileSync("magick", ["identify", "-format", "%wx%h %[channels]", out]).toString();
  if (!size.startsWith(`${width}x${height} `) || size.includes("a")) throw new Error(`${name}: ${size}`);
  made.push(name);
  console.log(`${name}.png ${width}x${height}`);
}

try {
  for (const [device, set] of Object.entries(sets)) {
    for (const [name, shot, caption] of set.shots) {
      if (!existsSync(join(here, "raw", device, `${shot}.png`))) throw new Error(`missing raw/${device}/${shot}.png`);
      render(`${device}/${name}`, set.width, set.height, storePage(device, shot, caption));
      // Apple also asks for the medium iPhone size. The shape is the same to within a
      // pixel, so that set is the large one made smaller.
      if (device === "iphone" && made.includes(`iphone/${name}`)) {
        const out = join(here, "iphone-6.3", `${name}.png`);
        mkdirSync(dirname(out), { recursive: true });
        execFileSync("magick", [join(here, "iphone", `${name}.png`), "-resize", "1206x2622!", "-strip",
          "-define", "png:color-type=2", out]);
        console.log(`iphone-6.3/${name}.png 1206x2622`);
      }
    }
  }
  for (const [name, [width, height, body]] of Object.entries(extras)) render(name, width, height, body);

  // The contact sheet: every store image, in order, one row per device.
  if (!only) {
    const cell = (device, name, h) => `<img src="file://${here}/${device}/${name}.png" style="height:${h}px; display:block">`;
    const row = (device, h) => `<div style="display:flex; gap:24px; margin-bottom:56px">${sets[device].shots.map(([n]) => cell(device, n, h)).join("")}</div>`;
    const label = (t) => `<p style="font:500 22px 'Geist Mono'; letter-spacing:.08em; color:${secondary}; margin-bottom:20px">${t}</p>`;
    const width = 2400;
    const body = `<body style="width:${width}px; padding:56px">
      ${label("IPHONE 6.9″ · 1320 × 2868")}${row("iphone", 560)}
      ${label("IPAD 13″ · 2752 × 2064")}${row("ipad", 270)}
      ${label("MAC · 2880 × 1800")}${row("mac", 225)}
    </body>`;
    render("contact-sheet", width, 56 + 42 * 3 + 560 + 270 + 225 + 56 * 3, body);
  }
} finally {
  rmSync(work, { recursive: true, force: true });
}
