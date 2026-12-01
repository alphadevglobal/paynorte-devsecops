// Converte os SVGs de docs/ em PNG (2x) para README e slides.
const sharp = require("sharp");
const path = require("path");
const docs = path.resolve(__dirname, "../../docs");
(async () => {
  for (const name of ["arquitetura-pipeline", "arquitetura-aws"]) {
    await sharp(path.join(docs, `${name}.svg`), { density: 144 }).png().toFile(path.join(docs, `${name}.png`));
    console.log("ok", `${name}.png`);
  }
})();
