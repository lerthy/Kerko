import puppeteer from "puppeteer-core"; import path from "path";
const b = await puppeteer.launch({ executablePath: "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome", headless: "new" });
const p = await b.newPage(); await p.setViewport({ width: 1600, height: 1200, deviceScaleFactor: 3 });
await p.goto("file://" + path.resolve("poster.html"), { waitUntil: "load" });
await p.screenshot({ path: "Kerko_Poster.png" });
await p.pdf({ path: "Kerko_Poster.pdf", width: "1600px", height: "1200px", printBackground: true });
await b.close();
