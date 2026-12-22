// Fabrique l'habillage du HUD de patrouille : une seule image (lames, rampe de LED, icones, lettres) et ses coordonnees.
//
//   node tools/build-hud.mjs
//
// Ecrit scripts/leonida_dispatch/hud/atlas.png et scripts/lib/leonida_dispatch/affichage/hud_atlas.luau.
// Il faut Node et Microsoft Edge ou Google Chrome (LEONIDA_BROWSER pour un autre chemin) : le navigateur dessine, sans fenetre.
// Police : Barlow Condensed (SIL OFL 1.1), le fichier du site. Une unite du HUD (ecran de 1080 lignes) fait 2 pixels ici,
// donc l'image est nette jusqu'en 4K.
import { execFileSync } from "node:child_process";
import { existsSync, mkdtempSync, readFileSync, rmSync, writeFileSync, copyFileSync, mkdirSync } from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join } from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";
import { deflateSync } from "node:zlib";

const root = dirname(dirname(fileURLToPath(import.meta.url)));
const browser = [process.env.LEONIDA_BROWSER, "C:/Program Files (x86)/Microsoft/Edge/Application/msedge.exe",
    "C:/Program Files/Google/Chrome/Application/chrome.exe"].find((p) => p && existsSync(p));
if (!browser) throw new Error("Edge ou Chrome introuvable");
const font = readFileSync(join(root, "docs/assets/fonts/barlow-condensed-700.woff2")).toString("base64");

// --- execute dans la page
async function paint() {
    const W = 2048, H = 2048, U = 2, K = 0.21; // K : pente des lames et des lettres
    const face = new FontFace("Hud", `url(data:font/woff2;base64,${FONT})`, { weight: "700" });
    document.fonts.add(await face.load());
    const cv = document.createElement("canvas"); cv.width = W; cv.height = H;
    const g = cv.getContext("2d", { willReadFrequently: true });
    const sprites = {}, regions = [];
    let px = 2, py = 2, row = 0;
    function cell(w, h) {
        w = Math.ceil(w); h = Math.ceil(h);
        if (px + w + 2 > W) { px = 2; py += row + 3; row = 0; }
        const at = [px, py]; px += w + 3; row = Math.max(row, h);
        if (py + h > H) throw new Error("atlas plein");
        return at;
    }
    // w, h en unites, sans la marge ; draw recoit un repere en unites, origine au coin de la forme
    function sprite(name, w, h, pad, tint, draw) {
        const [x, y] = cell((w + pad * 2) * U, (h + pad * 2) * U);
        g.save(); g.beginPath(); g.rect(x, y, (w + pad * 2) * U, (h + pad * 2) * U); g.clip();
        g.translate(x + pad * U, y + pad * U); g.scale(U, U); draw(g); g.restore();
        sprites[name] = [x, y, (w + pad * 2) * U, (h + pad * 2) * U, pad];
        regions.push([x, y, (w + pad * 2) * U, (h + pad * 2) * U, tint]);
    }
    const blade = (x, y, w, h) => { const s = K * h; g.beginPath(); g.moveTo(x + s, y); g.lineTo(x + w, y); g.lineTo(x + w - s, y + h); g.lineTo(x, y + h); g.closePath(); };
    const lin = (x0, y0, x1, y1, ...stops) => { const q = g.createLinearGradient(x0, y0, x1, y1); for (const [t, c] of stops) q.addColorStop(t, c); return q; };

    // --- lames sombres
    function dark(w, h, top, bottom, stripes) {
        g.save(); g.shadowColor = "rgba(0,0,0,.55)"; g.shadowBlur = 10; g.shadowOffsetY = 3; blade(0, 0, w, h); g.fillStyle = "rgba(9,11,16,.5)"; g.fill(); g.restore();
        blade(0, 0, w, h); g.fillStyle = lin(0, 0, 0, h, [0, top], [1, bottom]); g.fill();
        g.save(); blade(0, 0, w, h); g.clip();
        if (stripes === true) for (let i = 0; i < 9; i++) { // hachures discretes a droite
            const x = w - 128 + i * 15;
            g.beginPath(); g.moveTo(x + 24, 0); g.lineTo(x + 30, 0); g.lineTo(x + 30 - h * .7, h); g.lineTo(x + 24 - h * .7, h); g.closePath();
            g.fillStyle = `rgba(255,255,255,${.008 + i * .004})`; g.fill();
        }
        if (stripes === "court") for (let i = 0; i < 5; i++) { blade(w - 92 + i * 15, 0, 7 + K * h, h); g.fillStyle = `rgba(255,255,255,${.012 + i * .006})`; g.fill(); }
        g.fillStyle = "rgba(255,255,255,.20)"; g.fillRect(0, 0, w, 1);
        g.restore();
    }
    const BW = 452; // largeur de la colonne ; chaque lame ajoute sa pente
    const LED_N = 14, LED_H = 8, BAR_H = 16;
    sprite("bar", BW + K * BAR_H, BAR_H, 8, false, () => {
        dark(BW + K * BAR_H, BAR_H, "rgba(20,23,30,.96)", "rgba(6,7,10,.96)", false);
        const step = (BW - 12) / LED_N;
        for (let i = 0; i < LED_N; i++) {
            blade(6 + i * step + K * 4, 4, step - 3 + K * LED_H, LED_H);
            g.fillStyle = i < LED_N / 2 ? "rgba(24,52,96,.95)" : "rgba(92,24,28,.95)"; g.fill();
        }
    });
    sprite("main", BW + K * 88, 88, 8, false, () => dark(BW + K * 88, 88, "rgba(23,26,34,.93)", "rgba(9,11,16,.90)", true));
    sprite("foot", BW + K * 30, 30, 8, false, () => dark(BW + K * 30, 30, "rgba(14,17,23,.92)", "rgba(9,11,16,.88)", false));
    // lame de largeur libre : bout gauche, milieu, bout droit
    sprite("tag", 80, 34, 8, false, () => dark(80, 34, "rgba(17,20,27,.92)", "rgba(9,11,16,.88)", false));

    // --- notifications : une lame et son bout colore par hauteur (1 a 5 lignes), etirees en largeur comme "tag"
    const NOTE_H = (k) => 26 + 22 * k;
    for (const k of [5, 4, 3, 2, 1]) {
        const h = NOTE_H(k), w = 52 + K * h;
        sprite("note" + k, 160, h, 8, false, () => dark(160, h, "rgba(23,26,34,.94)", "rgba(9,11,16,.92)", "court"));
        sprite("cap" + k, w, h, 2, true, () => {
            blade(0, 0, w, h); g.fillStyle = lin(0, 0, 0, h, [0, "rgba(255,255,255,1)"], [1, "rgba(255,255,255,.78)"]); g.fill();
        });
    }

    // --- service militaire (m_*) : les memes lames, tole olive et camouflage, bande de danger au lieu des hachures
    let seed = 1;
    const rnd = () => (seed = seed * 16807 % 2147483647) / 2147483647;
    function camo(w, h, a, edge, seedling) {
        seed = seedling;
        g.save(); g.shadowColor = "rgba(0,0,0,.55)"; g.shadowBlur = 10; g.shadowOffsetY = 3; blade(0, 0, w, h); g.fillStyle = "rgba(12,15,8,.5)"; g.fill(); g.restore();
        blade(0, 0, w, h); g.fillStyle = `rgba(37,45,25,${a})`; g.fill();
        g.save(); blade(0, 0, w, h); g.clip();
        for (const [color, count, size] of [["rgba(60,72,38,.62)", w * h / 1500, 20], ["rgba(20,25,14,.72)", w * h / 1900, 17], ["rgba(84,74,46,.42)", w * h / 3400, 13]])
            for (let i = 0; i < Math.max(2, count); i++) { // taches allongees, bord irregulier
                const x = rnd() * w, y = rnd() * h, n = 9, r = size * (.5 + rnd() * .8), pts = [];
                for (let k = 0; k < n; k++) { const t = k / n * 6.283, q = r * (.55 + rnd() * .6); pts.push([x + Math.cos(t) * q * 1.7, y + Math.sin(t) * q * .62]); }
                g.beginPath(); g.moveTo((pts[0][0] + pts[n - 1][0]) / 2, (pts[0][1] + pts[n - 1][1]) / 2);
                pts.forEach((p, k) => { const o = pts[(k + 1) % n]; g.quadraticCurveTo(p[0], p[1], (p[0] + o[0]) / 2, (p[1] + o[1]) / 2); });
                g.fillStyle = color; g.fill();
            }
        blade(0, 0, w, h); g.fillStyle = lin(0, 0, 0, h, [0, "rgba(10,13,6,.30)"], [1, "rgba(6,8,4,.62)"]); g.fill(); // le texte reste lisible
        if (edge) for (let i = 0; i < 6; i++) { blade(w - 98 + i * 15, 0, 7 + K * h, h); g.fillStyle = `rgba(214,178,74,${.02 + i * .012})`; g.fill(); }
        g.fillStyle = "rgba(220,232,176,.28)"; g.fillRect(0, 0, w, 1);
        g.restore();
    }
    sprite("m_bar", BW + K * BAR_H, BAR_H, 8, false, () => {
        camo(BW + K * BAR_H, BAR_H, .97, false, 11);
        for (let i = 0; i < LED_N; i++) { const s = (BW - 12) / LED_N; blade(6 + i * s + K * 4, 4, s - 3 + K * LED_H, LED_H); g.fillStyle = i % 2 ? "rgba(16,20,10,.95)" : "rgba(26,32,16,.95)"; g.fill(); }
    });
    sprite("m_main", BW + K * 88, 88, 8, false, () => camo(BW + K * 88, 88, .95, true, 23));
    sprite("m_foot", BW + K * 30, 30, 8, false, () => camo(BW + K * 30, 30, .94, false, 37));
    sprite("m_tag", 80, 34, 8, false, () => camo(80, 34, .94, false, 41));
    sprite("m_gauge", 280, 46, 8, false, () => camo(280, 46, .92, false, 53));
    for (const k of [5, 4, 3, 2, 1]) sprite("m_note" + k, 236, NOTE_H(k), 8, false, () => camo(236, NOTE_H(k), .95, true, 60 + k));

    // --- pieces blanches, colorees dans le jeu
    const step = (BW - 12) / LED_N;
    sprite("led", step - 3 + K * LED_H, LED_H, 2, true, () => {
        blade(0, 0, step - 3 + K * LED_H, LED_H); g.fillStyle = lin(0, 0, 0, LED_H, [0, "rgba(255,255,255,.88)"], [.45, "#fff"], [1, "rgba(255,255,255,.82)"]); g.fill();
    });
    sprite("glow", 72, 40, 0, true, () => {
        g.save(); g.scale(1, 40 / 72); const q = g.createRadialGradient(36, 36, 4, 36, 36, 36);
        q.addColorStop(0, "rgba(255,255,255,.75)"); q.addColorStop(.4, "rgba(255,255,255,.26)"); q.addColorStop(1, "rgba(255,255,255,0)");
        g.fillStyle = q; g.fillRect(0, 0, 72, 72); g.restore();
    });
    sprite("tile", 106 + K * 88, 88, 2, true, () => {
        const w = 106 + K * 88; blade(0, 0, w, 88); g.fillStyle = lin(0, 0, 0, 88, [0, "rgba(255,255,255,1)"], [1, "rgba(255,255,255,.80)"]); g.fill();
    });
    sprite("gloss", 106 + K * 88, 88, 2, true, () => { // reflet en biais par-dessus la plaque
        const w = 106 + K * 88; g.save(); blade(0, 0, w, 88); g.clip();
        g.beginPath(); g.moveTo(0, 0); g.lineTo(w, 0); g.lineTo(w, 20); g.lineTo(0, 62); g.closePath();
        g.fillStyle = "rgba(255,255,255,.13)"; g.fill(); g.restore();
    });
    sprite("sweep", 90, 88, 0, true, () => { // eclat qui traverse la lame quand la situation change
        for (let i = 0; i < 60; i++) {
            const a = Math.sin((i + .5) / 60 * Math.PI) ** 2 * .42; const s = K * 88, x = i * (70 / 60);
            g.beginPath(); g.moveTo(x + s, 0); g.lineTo(x + s + 1.3, 0); g.lineTo(x + 1.3, 88); g.lineTo(x, 88); g.closePath(); g.fillStyle = `rgba(255,255,255,${a})`; g.fill();
        }
    });
    sprite("seg", 60 + K * 5, 5, 1, true, () => { blade(0, 0, 60 + K * 5, 5); g.fillStyle = "#fff"; g.fill(); });
    sprite("tick", 3 + K * 14, 14, 1, true, () => { blade(0, 0, 3 + K * 14, 14); g.fillStyle = "#fff"; g.fill(); });
    for (let i = 0; i < 24; i++) sprite("arrow" + i, 20, 20, 1, true, () => { // 0 = vers le haut, puis sens horaire, 15 degres
        g.translate(10, 10); g.rotate(i * Math.PI / 12); g.beginPath(); g.moveTo(0, -9); g.lineTo(7, 8); g.lineTo(0, 4); g.lineTo(-7, 8); g.closePath(); g.fillStyle = "#fff"; g.fill();
    });

    // --- icones, 20 x 20
    const F = (d) => g.fill(new Path2D(d), "evenodd");
    const icon = (name, draw) => sprite("i_" + name, 20, 20, 1, true, () => { g.fillStyle = g.strokeStyle = "#fff"; g.lineJoin = g.lineCap = "round"; draw(); });
    icon("car", () => { g.fillRect(6.5, 1.5, 3, 2); g.fillRect(10.5, 1.5, 3, 2); F("M5.6 4.2h8.8l2 5.2 1.6 1.4v6.4a.8.8 0 0 1-.8.8h-1.6a.8.8 0 0 1-.8-.8V16H5.2v1.2a.8.8 0 0 1-.8.8H2.8a.8.8 0 0 1-.8-.8v-6.4l1.6-1.4zM6.8 5.8 5.5 9.3h9L13.2 5.8zM5 11.4a1.3 1.3 0 1 0 .01 0zM15 11.4a1.3 1.3 0 1 0 .01 0z"); });
    icon("shield", () => F("M10 1.2 17.4 3.8v5.4c0 4.6-3 7.8-7.4 9.6-4.4-1.8-7.4-5-7.4-9.6V3.8zM10 5.2l-1.3 2.9-3.1.3 2.4 2-.7 3.1L10 11.9l2.7 1.6-.7-3.1 2.4-2-3.1-.3z"));
    icon("cuffs", () => { g.lineWidth = 2.1; for (const x of [5.4, 14.6]) { g.beginPath(); g.arc(x, 12, 4, 0, 7); g.stroke(); } g.beginPath(); g.moveTo(8, 7.6); g.quadraticCurveTo(10, 4.4, 12, 7.6); g.stroke(); });
    icon("partner", () => { for (const [x, y, r] of [[7, 6.4, 3], [14, 7.4, 2.4]]) { g.beginPath(); g.arc(x, y, r, 0, 7); g.fill(); } F("M1.4 17c0-4.4 2.2-6.4 5.6-6.4s5.6 2 5.6 6.4zM13.8 17c0-2.6-.6-4.6-1.8-6 .6-.2 1.2-.3 2-.3 2.8 0 4.6 1.8 4.6 6.3z"); });
    icon("heli", () => { g.fillRect(2, 2.6, 15, 1.7); g.fillRect(9, 4, 1.8, 2.4); F("M6 6.4h5.2c3.6 0 6 2.8 6 5.4 0 1.4-1 2.4-2.6 2.4H9.2L6.6 11.4 1 9.6V7h1.6l.8 1.2H6zM12 8.2v3.2h3.4c-.4-1.8-1.6-3-3.4-3.2z"); g.fillRect(5.4, 16, 11.4, 1.6); g.fillRect(8, 14, 1.4, 2.4); g.fillRect(13, 14, 1.4, 2.4); });
    icon("medic", () => F("M7.2 1.8h5.6v5.4h5.4v5.6h-5.4v5.4H7.2v-5.4H1.8V7.2h5.4z"));
    icon("tow", () => { g.lineWidth = 2.4; g.beginPath(); g.moveTo(10, 1.8); g.lineTo(10, 7); g.stroke(); g.beginPath(); g.arc(10, 11.6, 4.6, -Math.PI / 2, Math.PI * .85); g.stroke(); g.fillRect(6.6, 1, 6.8, 2.4); });
    icon("barrier", () => { g.fillRect(1, 4.6, 18, 7); g.fillRect(3.2, 11, 2.2, 7); g.fillRect(14.6, 11, 2.2, 7);
        g.globalCompositeOperation = "destination-out"; for (const x of [3.4, 9, 14.6]) { g.beginPath(); g.moveTo(x + 2.4, 5.8); g.lineTo(x + 4.6, 5.8); g.lineTo(x + 1.6, 10.4); g.lineTo(x - .6, 10.4); g.closePath(); g.fill(); } });
    icon("flag", () => { g.fillRect(3.4, 1.6, 1.9, 17); F("M6.4 2.6h10.8l-2.8 4 2.8 4H6.4z"); });

    const cut = (draw) => { g.save(); g.globalCompositeOperation = "destination-out"; draw(); g.restore(); };
    icon("radio", () => { g.fillRect(5, .8, 2, 6); F("M5 6h8.4a1.6 1.6 0 0 1 1.6 1.6v10a1.6 1.6 0 0 1-1.6 1.6H6.6A1.6 1.6 0 0 1 5 17.6zM7.2 8.2v3.4h5.6V8.2zM7.2 13.2v1.3h5.6v-1.3zM7.2 15.7V17h5.6v-1.3z");
        g.lineWidth = 1.5; for (const r of [3, 5.8]) { g.beginPath(); g.arc(11, 4.6, r, -.75, .35); g.stroke(); } });
    icon("alert", () => F("M10 1.4 19 17.6a.8.8 0 0 1-.7 1.2H1.7a.8.8 0 0 1-.7-1.2zM8.9 7.2l.3 5.6h1.6l.3-5.6zM10 14.1a1.2 1.2 0 1 0 .01 0z"));
    icon("check", () => { g.lineWidth = 3.4; g.beginPath(); g.moveTo(3, 10.6); g.lineTo(8, 15.6); g.lineTo(17.2, 5); g.stroke(); });
    icon("doc", () => F("M4 1.4h8.2L16.4 5.6v12a1 1 0 0 1-1 1H4a1 1 0 0 1-1-1V2.4a1 1 0 0 1 1-1zM6 7.2v1.7h7.4V7.2zM6 10.6v1.7h7.4v-1.7zM6 14v1.7h4.6V14z"));
    icon("wrench", () => { g.lineWidth = 3.6; g.beginPath(); g.moveTo(4, 16); g.lineTo(11.6, 8.4); g.stroke(); g.beginPath(); g.arc(13.6, 6.4, 5, 0, 7); g.fill(); cut(() => { g.lineCap = "butt"; g.lineWidth = 3.6; g.beginPath(); g.moveTo(13.4, 6.6); g.lineTo(20, 0); g.stroke(); }); });
    icon("gun", () => F("M1.4 5h16.2l1 1.2v3.2h-7.2l-.8 2.4a1.4 1.4 0 0 1-1.3.9H7.2l-1.1 4.5H2l1.7-7.4H1.4zM8.2 9.4l-.5 1.8h1.2l.6-1.8z"));
    icon("star", () => F("M10 1.2l2.6 5.7 6.2.7-4.6 4.2 1.3 6.1L10 14.8l-5.5 3.1 1.3-6.1L1.2 7.6l6.2-.7z"));

    // service militaire
    icon("jet", () => F("M10 .8c.9 1 1.3 2.6 1.3 4.4v2.2l7.2 5.4v1.9l-7.2-1.8-.3 3.2 2.6 1.8v1.3L10 18.4l-3.6.8v-1.3L9 16.1l-.3-3.2-7.2 1.8v-1.9l7.2-5.4V5.2C8.7 3.4 9.1 1.8 10 .8z"));
    icon("missile", () => { g.translate(10, 10); g.rotate(Math.PI / 4); F("M0-10.4c1.5 1.6 2 3.2 2 5V5l3 3v2.4L1.6 9.2H-1.6L-5 10.4V8l3-3v-10.4c0-1.8.5-3.4 2-5z"); });
    icon("bomb", () => { g.translate(10, 10); g.rotate(-Math.PI / 5); F("M-3.2-9.4h6.4L2-6.2C4-4.6 4.7-2 4.7 1c0 4-2 7-4.7 9-2.7-2-4.7-5-4.7-9 0-3 .7-5.6 2.7-7.200zM-3.9-1.400v1.500h7.800v-1.500z"); });
    icon("flare", () => { g.lineWidth = 1.9; for (let i = 0; i < 8; i++) { const t = i * Math.PI / 4, r = i % 2 ? 6.6 : 8.6; g.beginPath(); g.moveTo(10 + Math.cos(t) * 4.2, 10 + Math.sin(t) * 4.2); g.lineTo(10 + Math.cos(t) * r, 10 + Math.sin(t) * r); g.stroke(); } g.beginPath(); g.arc(10, 10, 2.6, 0, 7); g.fill(); });
    icon("tank", () => { F("M6 5h6.600l1 1.200H19.400v1.700h-5.500L13.6 9.600H5zM2.6 10.400h14.200l2 2.2-1.8 3.600a1.5 1.5 0 0 1-1.3.8H4.200a1.5 1.5 0 0 1-1.3-.8L1 12.600z"); cut(() => { for (const x of [5, 8.4, 11.8, 15.2]) { g.beginPath(); g.arc(x, 14, 1.1, 0, 7); g.fill(); } }); });
    icon("truck", () => { F("M1 4.600h10.400v9.600H1zM12.4 7.200h3.800l2.8 3.400v3.600h-6.600zM13.7 8.500v2.300h3.500l-1.7-2.300z"); for (const x of [5, 15]) { cut(() => { g.beginPath(); g.arc(x, 14.8, 3.1, 0, 7); g.fill(); }); g.beginPath(); g.arc(x, 14.8, 2.1, 0, 7); g.fill(); } });
    icon("boat", () => { F("M7.4 3.600h3.200l1 2.600h2.600l1.2 3.400h3.400l-2.6 5H3.600L1 9.600h5.200z"); g.lineWidth = 1.5; g.beginPath(); g.moveTo(1.4, 17.4); g.quadraticCurveTo(4, 15.6, 6.4, 17.4); g.quadraticCurveTo(9, 19, 11.4, 17.4); g.quadraticCurveTo(14, 15.6, 18.6, 17.4); g.stroke(); });
    icon("camera", () => F("M7 3.400h6l1.3 2.200H18a1 1 0 0 1 1 1v9a1 1 0 0 1-1 1H2a1 1 0 0 1-1-1v-9a1 1 0 0 1 1-1h3.700zM10 7.200a4 4 0 1 0 .01 0zM10 9a2.2 2.2 0 1 1-.01 0z"));
    icon("fuel", () => { F("M3 2.400a1 1 0 0 1 1-1h7a1 1 0 0 1 1 1v14.800h1v1.500H2v-1.500h1zM5 3.600v4h5v-4z"); g.lineWidth = 1.7; g.beginPath(); g.moveTo(12, 10.4); g.lineTo(14, 10.4); g.lineTo(14, 14.4); g.quadraticCurveTo(15.6, 16.4, 17, 14.4); g.lineTo(17, 7.6); g.lineTo(14.6, 4.8); g.stroke(); });
    icon("parachute", () => { F("M10 1.200c5 0 8.6 3 8.8 7-1.4-1.1-3-1.1-4.4 0-1.3-1.1-3-1.1-4.4 0-1.4-1.1-3.1-1.1-4.4 0-1.4-1.1-3-1.1-4.4 0 .2-4 3.8-7 8.8-7z"); g.lineWidth = 1.1; for (const x of [1.6, 7, 13, 18.4]) { g.beginPath(); g.moveTo(x, 8.4); g.lineTo(10, 15); g.stroke(); } g.fillRect(7.8, 14.4, 4.4, 4.4); });
    icon("crosshair", () => { g.lineWidth = 1.9; g.beginPath(); g.arc(10, 10, 6, 0, 7); g.stroke(); for (const [x, y] of [[10, 0], [10, 14.4], [0, 10], [14.4, 10]]) x === 10 ? g.fillRect(9.1, y + .6, 1.8, 5) : g.fillRect(x + .6, 9.1, 5, 1.8); g.beginPath(); g.arc(10, 10, 1.4, 0, 7); g.fill(); });

    // --- lettres. big et small : capitales penchees ; body : texte droit
    const upper = "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789 .,:;!?'\"%&()+-/#$*@_=<>[]|\u00b7\u2022\u2026\u2019\u2013\u2014\u00b0\u00ab\u00bb\u20ac\u00a1\u00bf"
        + "\u00c0\u00c1\u00c2\u00c3\u00c4\u00c5\u00c6\u00c7\u00c8\u00c9\u00ca\u00cb\u00cc\u00cd\u00ce\u00cf\u00d1\u00d2\u00d3\u00d4\u00d5\u00d6\u00d8\u00d9\u00da\u00db\u00dc\u00dd\u0152";
    const lower = "abcdefghijklmnopqrstuvwxyz\u00e0\u00e1\u00e2\u00e3\u00e4\u00e5\u00e6\u00e7\u00e8\u00e9\u00ea\u00eb\u00ec\u00ed\u00ee\u00ef\u00f1\u00f2\u00f3\u00f4\u00f5\u00f6\u00f8\u00f9\u00fa\u00fb\u00fc\u00fd\u00ff\u0153\u00df";
    const fonts = {};
    function letters(name, cap, slant, chars) {
        g.font = "700 100px Hud"; const em = cap * 100 / g.measureText("H").actualBoundingBoxAscent;
        const out = {}; g.font = `700 ${em}px Hud`; g.fillStyle = "#fff"; g.textBaseline = "alphabetic";
        for (const ch of chars) {
            const m = g.measureText(ch), up = Math.ceil(m.actualBoundingBoxAscent) + 1, down = Math.ceil(m.actualBoundingBoxDescent) + 1;
            const l = Math.floor(-m.actualBoundingBoxLeft - slant * Math.max(down, 0)) - 1, r = Math.ceil(m.actualBoundingBoxRight + slant * up) + 1;
            if (ch === " ") { out[32] = [0, 0, 0, 0, 0, 0, m.width]; continue; }
            const w = r - l, h = up + down, [x, y] = cell(w, h);
            g.save(); g.beginPath(); g.rect(x, y, w, h); g.clip(); g.setTransform(1, 0, -slant, 1, x - l, y + up); g.fillText(ch, 0, 0); g.restore();
            regions.push([x, y, w, h, true]);
            out[ch.codePointAt(0)] = [x, y, w, h, l, -up, m.width]; // decalage depuis la plume, ligne de base
        }
        fonts[name] = { cap, glyphs: out };
    }
    letters("big", 44, K, upper);
    letters("small", 26, K, upper);
    letters("body", 26, 0, upper + lower);

    // pixels : les pieces a colorer sont blanches partout, sinon le filtrage du jeu assombrit leurs bords
    const img = g.getImageData(0, 0, W, H), d = img.data;
    for (let i = 0; i < d.length; i += 4) if (d[i + 3] === 0) { d[i] = 9; d[i + 1] = 11; d[i + 2] = 16; }
    for (const [x, y, w, h, tint] of regions) if (tint)
        for (let yy = y; yy < y + h; yy++) for (let xx = x; xx < x + w; xx++) { const i = (yy * W + xx) * 4; d[i] = d[i + 1] = d[i + 2] = 255; }
    let s = ""; for (let i = 0; i < d.length; i += 32768) s += String.fromCharCode(...d.subarray(i, i + 32768));
    const out = document.createElement("pre"); out.id = "out";
    out.textContent = JSON.stringify({ W, H, U, K, BW, LED_N, sprites, fonts, used: py + row, data: btoa(s) });
    document.body.append(out);
}

const tmp = mkdtempSync(join(tmpdir(), "leonida-hud-"));
let dom;
try {
    const page = join(tmp, "hud.html");
    writeFileSync(page, `<!doctype html><meta charset="utf-8"><body><script>const FONT="${font}";(${paint})().catch(e=>{const p=document.createElement("pre");p.id="out";p.textContent="ERREUR "+e;document.body.append(p)})</script>`);
    dom = execFileSync(browser, ["--headless=new", "--disable-gpu", "--no-first-run", `--user-data-dir=${join(tmp, "profil")}`,
        "--virtual-time-budget=20000", "--dump-dom", pathToFileURL(page).href], { maxBuffer: 1 << 28, timeout: 60000, stdio: ["ignore", "pipe", "ignore"] }).toString("utf8");
} finally {
    try { rmSync(tmp, { recursive: true, force: true, maxRetries: 5, retryDelay: 200 }); } catch { /* le navigateur ferme encore ses fichiers */ }
}
const body = /<pre id="?out"?>([\s\S]*?)<\/pre>/.exec(dom)?.[1];
if (!body || body.startsWith("ERREUR")) throw new Error("dessin : " + (body ?? "aucun resultat"));
const r = JSON.parse(body.replaceAll("&lt;", "<").replaceAll("&gt;", ">").replaceAll("&amp;", "&"));

// --- PNG RGBA
const raw = Buffer.from(r.data, "base64"), line = r.W * 4;
const rows = Buffer.alloc((line + 1) * r.H);
for (let y = 0; y < r.H; y++) raw.copy(rows, y * (line + 1) + 1, y * line, (y + 1) * line);
const table = Array.from({ length: 256 }, (_, n) => { for (let k = 0; k < 8; k++) n = n & 1 ? 0xedb88320 ^ (n >>> 1) : n >>> 1; return n >>> 0; });
const crc = (b) => { let c = 0xffffffff; for (const v of b) c = table[(c ^ v) & 255] ^ (c >>> 8); return (c ^ 0xffffffff) >>> 0; };
const chunk = (type, data) => { const t = Buffer.concat([Buffer.from(type), data]), o = Buffer.alloc(data.length + 12); o.writeUInt32BE(data.length, 0); t.copy(o, 4); o.writeUInt32BE(crc(t), data.length + 8); return o; };
const head = Buffer.alloc(13); head.writeUInt32BE(r.W, 0); head.writeUInt32BE(r.H, 4); head.set([8, 6, 0, 0, 0], 8);
mkdirSync(join(root, "scripts/leonida_dispatch/hud"), { recursive: true });
writeFileSync(join(root, "scripts/leonida_dispatch/hud/atlas.png"), Buffer.concat([Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]),
    chunk("IHDR", head), chunk("IDAT", deflateSync(rows, { level: 9 })), chunk("IEND", Buffer.alloc(0))]));
copyFileSync(join(root, "docs/assets/fonts/barlowcondensed-OFL.txt"), join(root, "scripts/leonida_dispatch/hud/OFL.txt"));

// --- coordonnees
const n = (v) => String(Math.round(v * 100) / 100);
const lua = ["-- Fabrique par tools/build-hud.mjs ; ne pas modifier. Lettres : Barlow Condensed (SIL Open Font License 1.1).",
    `return { width = ${r.W}, height = ${r.H}, unit = ${r.U}, slope = ${r.K}, column = ${r.BW}, leds = ${r.LED_N},`,
    "-- { x, y, largeur, hauteur, marge en unites }", "sprites = {",
    ...Object.entries(r.sprites).map(([k, v]) => `    ${k} = { ${v.map(n).join(", ")} },`), "},",
    "-- code = { x, y, largeur, hauteur, decalage x, decalage y depuis la ligne de base, avance }", "fonts = {"];
for (const [k, f] of Object.entries(r.fonts)) {
    lua.push(`    ${k} = { cap = ${f.cap}, glyphs = {`);
    for (const [c, v] of Object.entries(f.glyphs)) lua.push(`        [${c}] = { ${v.map(n).join(", ")} },`);
    lua.push("    } },");
}
lua.push("} }", "");
writeFileSync(join(root, "scripts/lib/leonida_dispatch/affichage/hud_atlas.luau"), lua.join("\n"));
console.log(`atlas ${r.W} x ${r.H}, ${r.used} lignes utilisees, ${Object.keys(r.sprites).length} pieces`);
