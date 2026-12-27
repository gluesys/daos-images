# SPDX-License-Identifier: Apache-2.0
# Copyright 2026 Gluesys Co., Ltd.
"""Build-time check of NIXL in this image: UCX's InfiniBand modules load with every
symbol resolved, a transfer between two agents delivers the bytes, one copy of the
RDMA libraries is mapped, and the interpreter then exits cleanly (the caller checks
the exit status). Needs neither a GPU nor an RDMA device."""
import ctypes
import glob
import os
import re
import time

import nixl_cu13
import torch
from nixl._api import nixl_agent, nixl_agent_config

libs = os.path.join(os.path.dirname(os.path.dirname(nixl_cu13.__file__)), "nixl_cu13.libs")
agents = [nixl_agent(n, nixl_agent_config(backends=["UCX"])) for n in ("a", "b")]
src = torch.arange(1 << 20, dtype=torch.uint8)
dst = torch.zeros_like(src)
for agent, t in zip(agents, (src, dst)):
    agent.register_memory(t)
a, b = agents
b.add_remote_agent(a.get_agent_metadata())
h = b.initialize_xfer("READ", b.get_xfer_descs([dst]), a.get_xfer_descs([src]), "a", b"done")
b.transfer(h)
end = time.time() + 30
while (state := b.check_xfer_state(h)) not in ("DONE", "ERR") and time.time() < end:
    time.sleep(0.01)
assert state == "DONE" and torch.equal(src, dst), state

# UCX only logs a module it cannot load, and goes on without that transport.
for m in ("libuct_ib", "libuct_ib_mlx5"):
    found = glob.glob(f"{libs}/ucx/{m}.so*")
    assert found, f"{m} is not in the wheel"
    ctypes.CDLL(found[0], mode=os.RTLD_NOW)

mapped = {line.split()[-1] for line in open("/proc/self/maps") if ".so" in line}
for lib in ("libibverbs", "libmlx5", "libnl-3", "libnl-route-3"):
    copies = [p for p in mapped if re.match(rf"{lib}[-.]", os.path.basename(p))]
    assert len(copies) == 1, f"{lib}: {copies}"
print("nixl: transfer ok, one copy of the RDMA libraries", flush=True)
