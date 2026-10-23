"""Reimplements buildCompositeRanking's maths to sanity-check the score in the
cases that matter, especially the one the user hit: a lone player with nothing."""

W = {"fama": 0.70, "tempo": 0.30}
SCALE = 1000


def scores(players, available=None):
    """players: {name: {"fama": n, "tempo": n}} -> {name: points}
    available: componentes cujo provider existe (None = todos)"""
    available = available or list(W)
    # 1a passada: acha o melhor de cada componente e descarta os que ninguem tem
    active = {}
    for part in available:
        best = max((p.get(part, 0) for p in players.values()), default=0)
        if best > 0:
            active[part] = best
    total_weight = sum(W[p] for p in active)
    out = {n: 0.0 for n in players}
    if total_weight <= 0:
        return {n: 0 for n in players}
    for part, best in active.items():
        w = W[part] / total_weight
        for name, p in players.items():
            out[name] += (p.get(part, 0) / best) * w
    return {n: int(v * SCALE + 0.5) for n, v in out.items()}


cases = [
    ("Sozinho, sem nada (o caso reportado)",
     {"Refugio Z": {"fama": 0, "tempo": 0}}),
    ("Sozinho, com progresso",
     {"Refugio Z": {"fama": 500, "tempo": 40}}),
    ("Novato entra num servidor maduro",
     {"Lider": {"fama": 10000, "tempo": 300},
      "Novato": {"fama": 0, "tempo": 0}}),
    ("Metade da fama do lider, sem tempo",
     {"Lider": {"fama": 1000, "tempo": 100},
      "Meio": {"fama": 500, "tempo": 0}}),
    ("So sobreviveu, nao fez missao (nao deve dominar)",
     {"Missoeiro": {"fama": 1000, "tempo": 10},
      "Camper": {"fama": 0, "tempo": 500}}),
    ("TsT ligado mas ninguem tem fama ainda (lider deve chegar a 1000)",
     {"A": {"fama": 0, "tempo": 100}, "B": {"fama": 0, "tempo": 50}, "C": {"fama": 0, "tempo": 0}}),
    ("Build Lite: provider de fama nem existe",
     {"A": {"tempo": 100}, "B": {"tempo": 50}}, ["tempo"]),
]

for case in cases:
    title, players = case[0], case[1]
    available = case[2] if len(case) > 2 else None
    print("\n" + title)
    result = scores(players, available)
    for name in sorted(result, key=lambda n: -result[n]):
        p = players[name]
        print("   %-12s fama=%-6s tempo=%-5s ->  %4d pts" %
              (name, p.get("fama", "-"), p.get("tempo", "-"), result[name]))
