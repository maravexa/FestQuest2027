# FestQuest Overworld Integration and Performance

CyberGIRL, terminal interaction, layer transitions, background work, renderer configuration, and GLB/model dressing are cross-cutting overworld concerns.

Use `JobSystem` for suitable off-main-thread CPU work, and treat scene cost, draw calls, triangles, culling, and Compatibility-renderer constraints as explicit performance contracts. Asset and scene changes require the relevant in-game measurement or focused verification.

Detailed implementation notes remain in [../../FESTQUEST_2027.md](../../FESTQUEST_2027.md) during staged decomposition.
