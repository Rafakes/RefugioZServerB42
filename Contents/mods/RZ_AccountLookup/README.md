# RZ_AccountLookup — contas por SteamID

Painel de admin **Contas por SteamID** (Lua, cliente) e, desde a 0.3.0, uma parte **Java (Storm), só no servidor** (`42/RZ_AccountLookup.jar`).

## Regras no login (Storm)

Valem só para contas de **jogador**. Conta da staff (cargo com poderes de admin, kick, ban ou edição de usuários) fica fora de tudo.

1. **Senha esquecida:** o jogador entra com o **mesmo usuário** e digita uma senha nova. Se o SteamID de quem conecta for o mesmo gravado na conta, o login passa e o próprio jogo grava a senha digitada como senha nova. Nunca vale para conta da staff, conta sem SteamID gravado, conta com 2 fatores ou senha em branco.
2. **Uma conta de jogador por SteamID:** uma conta nova num SteamID que já tem conta é recusada. A tela de conexão mostra qual conta ele já tem. O texto aparece depois de uma linha `UI_OnConnectFailed_`, porque o cliente ainda não carregou os mods nessa hora.
3. **Exceções:** no painel, clique direito → **Permitir contas extras...** define quantas contas de jogador aquele SteamID pode ter (1 = padrão). As exceções ficam em `Zomboid/Lua/RZ_AccountLimits_<servidor>.txt`.
4. SteamID que tem conta da staff não tem limite. Tela dividida não é afetada, porque os jogadores extras entram pela conexão do principal, sem conta própria.
5. O limite do painel substitui o `MaxAccountsPerUser` do servidor nos dois sentidos.

Cada login pelo SteamID e cada recusa vai para o log `user` com a marca `[RZ_AccountGuard]`.

## Chave de conta por SteamID para os mods Lua (Storm)

No Lua, `player:getSteamID()` vira número decimal e perde os últimos dígitos, então dois SteamIDs vizinhos geravam a mesma chave `steam:7.656119815514189E16` no Survivor Shop, no TheSurvivalTriade, no RankingZ e no NPCZ (mesmo saldo, mesmo progresso).

O jar registra no Lua do servidor a função `RZ_SteamIdForKey(player)`, que devolve o texto que vai depois de `steam:`:

- **a mesma chave de hoje**, quando ela é desse SteamID (nenhuma chave existente muda);
- **o SteamID exato**, quando essa chave já pertence a outro SteamID.

O dono de cada chave é a conta mais antiga da `whitelist` deste mundo, lida no primeiro uso e gravada em `Zomboid/Lua/RZ_SteamKeyOwners_<servidor>.txt` (`chave=steamid`). O arquivo vence o banco: apagar uma conta não passa a chave dela para outra pessoa. Colisões vão para o log `user` com a marca `[RZ_AccountGuard]`.

Os mods só usam a função quando ela existe; sem Storm, tudo continua como antes.

## Instalar

- Servidor com Storm (como o RZ_PerfStorm). `RZ_AccountLookup` precisa estar em `Mods=`, e a pasta precisa de `common/` e `42/`.
- Sem Storm, o painel funciona como antes, só sem a opção "Permitir contas extras".

## Compilar e testar

```
python java/build.py       # gera 42/RZ_AccountLookup.jar (JDK 25 em ~/.jdks)
python java/selfcheck.py   # aplica o patch na classe real do jogo + 19 casos das regras num SQLite em memória
```

O `selfcheck.py` também testa as chaves SteamID. Com `RZ_KEYFIXTURE=arquivo` (linhas `steamid=chave que o Lua gravou`, tiradas de um save real), ele confere se o Java gera exatamente o mesmo texto que o Kahlua. Esse arquivo tem SteamIDs de jogadores: não coloque no repositório.

Recompile e rode o `selfcheck.py` depois de atualizar o jogo ou o Storm. O patch fica em `ServerWorldDatabase.authClient(String, String, String, long, int)`.
