"""Check the Lua field against Matrix Rain Omni's own code, run in node.
Needs node and a checkout of the original (MR_REPO, default /home/user/ref/mr).
usage (from the addon folder): python3 -I tests/compare_engine.py"""
import subprocess, sys
import numpy as np
W, H, STEPS = 1600, 900, 200
fails = 0
for seed in (1, 2, 3):
    js = np.loadtxt(subprocess.run(['node', 'tools/refsim.cjs', str(W), str(H), str(STEPS), '1', str(seed)],
                                   capture_output=True, text=True, check=True).stdout.splitlines(), ndmin=2)
    lua = np.loadtxt(subprocess.run(['lua5.1', 'tools/dump_frame.lua', str(W), str(H), str(STEPS), '1', str(seed)],
                                    capture_output=True, text=True, check=True).stdout.splitlines(), ndmin=2)
    for what, f in (('copies', len), ('ink', lambda r: (r[:, 3] * r[:, 2] ** 2).sum() / 1e4),
                    ('mean size', lambda r: r[:, 2].mean()), ('mean alpha', lambda r: r[:, 3].mean())):
        a, b = f(js), f(lua)
        ok = abs(a - b) / a < 0.12
        fails += not ok
        print('seed %d %-10s engine %10.3f  lua %10.3f  %s' % (seed, what, a, b, 'ok' if ok else 'DIFFERENT'))
sys.exit(1 if fails else 0)
