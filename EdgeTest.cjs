// node EdgeTest.cjs, dependency: wasmoon. All SDK, UI and JSON calls stay in Lua tables.
const { LuaFactory } = require('wasmoon');
const fs = require('fs');
const path = require('path');
(async () => {
  const lua = await new LuaFactory().createEngine();
  try {
    const src = fs.readFileSync(path.join(__dirname, 'EdgeParry.lua'), 'utf8').replace(/^\uFEFF/, '');
    const test = fs.readFileSync(path.join(__dirname, 'mock.lua'), 'utf8');
    await lua.doString('local function mod(_ENV)\n' + src + '\nend\n' + test);
  } finally { lua.global.close(); }
})().catch(err => { console.error(err); process.exitCode = 1; });
