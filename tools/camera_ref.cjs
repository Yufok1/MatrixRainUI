// Prints Matrix Rain Omni's own camera rows for a few modes and times,
// so tests can hold the Lua port to them. Usage: node tools/camera_ref.cjs
const fs = require('fs'), path = require('path'), vm = require('vm');
const repo = process.env.MR_REPO || '/home/user/ref/mr';
const ctx = { window: {}, Math, Number };
ctx.self = ctx.window;
vm.createContext(ctx);
vm.runInContext(fs.readFileSync(path.join(repo, 'rain-camera-motion.js'), 'utf8'), ctx);
const M = ctx.window.RainCameraMotion || ctx.RainCameraMotion;
for (const mode of ['showcase', 'corkscrew', 'gyroscope'])
  for (const t of [0, 0.7, 3.3, 12.5, 61, 240]) {
    const a = M.angles(mode, t), r = M.rotation(a.yaw, a.pitch, a.roll);
    console.log([mode, t, a.yaw, a.pitch, a.roll, ...r].join(' '));
  }
