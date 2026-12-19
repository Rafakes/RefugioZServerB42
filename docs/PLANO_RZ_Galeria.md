# Plano — RZ_Galeria (pintura feita pelo jogador + galeria online)

Mod novo do Refúgio Z (B42, `require=RZ_UIKit`), pensado como **complemento (DLC) do Lifestyle**. O jogador **desenha o quadro** numa tela em branco, e as obras vão para uma aba **"Obras dos Jogadores"** no site do servidor.

Status: **só plano, sem código.** Itens marcados **[VERIFICAR]** ainda não foram confirmados no código do jogo ou do Lifestyle.

---

## 0. Resumo em 5 linhas

1. O jogador usa uma **tela em branco** e abre uma janela de pintura em pixels (grade + paleta).
2. O desenho fica salvo no **`modData` do item** (string compacta).
3. No mundo, o quadro na parede usa um **sprite genérico**. O desenho real aparece ao **inspecionar** (clique direito → "Ver pintura").
4. O servidor **grava a obra num arquivo** em `mod_storage`. O Lua não acessa a internet.
5. Um **programa fora do jogo** lê o arquivo, gera o PNG e envia para o **site**, que tem moderação e a aba de galeria.

---

## 1. Limites do jogo (o que guia o desenho do mod)

| Limite | Consequência |
|---|---|
| O Lua **não cria textura** em tempo de execução | Não dá para o quadro na parede mostrar o desenho. Usar sprite genérico e um visualizador em janela. |
| O Lua **não faz HTTP** | A ponte para o site é **por arquivo** (`getFileWriter`) e um programa externo. |
| `getFileWriter` (42.23+) grava em `Zomboid/mod_storage/<modid>/`, na pasta do mod **dono da função Lua mais interna** que o chama | A chamada ao `getFileWriter` tem que estar **dentro de um arquivo Lua do próprio RZ_Galeria**. Ver o comentário em `Contents/mods/ZonesRefugioZ/42/media/lua/server/ZRZ_AuroraBridge.lua:16`. |
| `modData` de item viaja na rede junto com o item | O desenho precisa ser **pequeno**: limite sugerido de ~4 KB por obra **[VERIFICAR tamanho seguro em MP]**. |
| Desenhar milhares de `drawRect` por quadro pesa | Grade de **32×32** no início (1024 células). Juntar células vizinhas da mesma cor numa linha só (*run merging*) na hora de desenhar. Depois testar 48×48 ou 64×64. |

---

## 2. Partes do sistema

```
[Jogo - cliente]          [Jogo - servidor]              [Fora do jogo]             [Site]
Janela de pintura  ──►  valida e salva no item  ──►  galeria.jsonl  ──►  programa  ──►  API do site
(RZ_UIKit)             grava em mod_storage           (mod_storage)      (gera PNG)     aba "Obras"
```

### 2.1 Itens
- `RZ_Galeria.TelaEmBranco`: tela em branco. Pode reaproveitar a tela do Lifestyle, se existir **[VERIFICAR no Lifestyle]**.
- `RZ_Galeria.QuadroPintado`: quadro pronto, com `modData.rzArt`.
- Receita ou origem da tela: decidir depois. Pode ser loot, receita de carpintaria ou o item do Lifestyle.

### 2.2 Formato do desenho (`modData.rzArt`)
```lua
modData.rzArt = {
    v      = 1,                 -- versão do formato
    id     = "srv-<timestamp>-<n>", -- id único, gerado pelo SERVIDOR
    w      = 32, h = 32,
    pal    = 1,                 -- id da paleta fixa (ex.: 16 cores)
    px     = "RLE...",          -- pixels: índice de cor + RLE, em texto
    titulo = "Pôr do sol",      -- até 40 caracteres
    autor  = "<username>",      -- preenchido pelo SERVIDOR, não pelo cliente
    data   = 1734600000,        -- timestamp do servidor
    hash   = "...",             -- hash de px (para detectar cópia ou alteração)
}
```
- A **paleta fixa** (16 ou 32 cores) deixa o desenho pequeno e com cara de "tinta".
- O RLE em texto, por exemplo `"a5b3c1..."` (cor em base36 + quantidade), é simples de ler em Lua e em Python ou JS.

### 2.3 Janela de pintura (cliente, RZ_UIKit)
- Usar a **skill `refugioz-ui`**: janela padrão RZ, base escura, vermelho só em detalhe.
- Ferramentas da v1: **pincel**, **borracha**, **balde**, **conta-gotas**, **desfazer** (pilha de 20 passos) e **limpar**.
- Paleta clicável, campo de título e botões **Salvar** e **Cancelar**.
- Zoom fixo: cada pixel vira um quadrado de 12 px na tela.
- Ao salvar, enviar `sendClientCommand("RZ_Galeria", "salvar", {itemId, w, h, pal, px, titulo})`.

### 2.4 Servidor (validação + gravação)
- Conferir: o item está no inventário do jogador, `w`/`h`/`pal` são permitidos, `px` decodifica para exatamente `w*h` células, e o título é limpo (tamanho e caracteres).
- Preencher `autor`, `data`, `id` e `hash` no **servidor**. O cliente não escolhe quem é o autor.
- Trocar o item: tela em branco vira `QuadroPintado` com o `modData`.
- **Antispam:** no máximo N obras por jogador por dia real (sandbox `RZ_Galeria.MaxPorDia`, padrão 5).
- Acrescentar **uma linha JSON** em `galeria.jsonl` (ver 2.5).

### 2.5 Arquivo de saída (ponte com o site)
`Zomboid/mod_storage/rz_galeria/galeria.jsonl`, com **uma obra por linha**, só acrescentando:
```json
{"v":1,"id":"srv-...","autor":"...","titulo":"...","data":1734600000,"w":32,"h":32,"pal":1,"px":"...","hash":"..."}
```
- Gravar com `getFileWriter(caminho, true, true)` (modo *append*) **[VERIFICAR assinatura no 42.23+]**.
- O programa externo guarda até qual linha já leu, para nunca reenviar.
- As paletas vão num arquivo à parte, `paletas.json`, gravado na inicialização. Assim o site sabe as cores.

### 2.6 Programa externo (ponte → site)
- Script pequeno (Python ou Node) que roda na máquina do servidor, por cron ou como serviço.
- Lê as linhas novas de `galeria.jsonl`, gera o **PNG** (escala ×8, sem suavizar) e envia com `POST` para a API do site, junto com o JSON.
- Pode ficar em `tools/rz_galeria_sync.py`, como os outros scripts de `tools/`.
- A chave da API fica em variável de ambiente ou arquivo local, **nunca no repositório**.

### 2.7 Site
- Aba **"Obras dos Jogadores"** com grade de miniaturas, página de cada obra (título, autor, data) e filtro por autor.
- **Moderação:** a obra entra como `pendente`. Um admin aprova ou recusa no painel, e só as aprovadas aparecem.
- Extras para depois: curtidas, "obra da semana" e concurso mensal (dá para ligar com o RankingZ).
- **[VERIFICAR]** De que é feito o site, onde ele está hospedado e se já recebe dados do servidor.

### 2.8 Ver a obra dentro do jogo
- Clique direito no `QuadroPintado` (no inventário ou na parede) → **"Ver pintura"** abre uma janela só de visualização, com título e autor.
- Ao pendurar na parede, usar um sprite genérico de "quadro pintado à mão" **[VERIFICAR como o Lifestyle pendura quadros]**.
- O `modData` precisa continuar no objeto quando o quadro é pendurado e retirado **[VERIFICAR]**.

---

## 3. Integração com o Lifestyle

**[VERIFICAR tudo isto: o código do Lifestyle não está no repositório.]**

- Achar a **ação de pintar** do Lifestyle (TimedAction) e o item que ela gera.
- Opção A (preferida): **embrulhar** a função que termina a ação. No fim, em vez do quadro aleatório, abrir a janela de pintura.
- Opção B: o RZ_Galeria tem sua própria ação "Pintar na tela" e usa só os itens e sprites do Lifestyle.
- Se o Lifestyle usa skill de arte, a skill pode liberar **mais cores** ou **telas maiores**.
- Manter o mod funcionando **sem** o Lifestyle (com sprite próprio), se possível.

---

## 4. Etapas de entrega

| Etapa | Entrega | Como testar |
|---|---|---|
| 1 | Janela de pintura isolada (abre por comando de debug), encode e decode de RLE | Desenhar, salvar, reabrir e ver o mesmo desenho |
| 2 | Itens + comando do servidor + validação + `modData` | MP local com 2 clientes: o outro jogador vê o quadro com "Ver pintura" |
| 3 | Gravação em `mod_storage/rz_galeria/galeria.jsonl` + `paletas.json` | Conferir o arquivo depois de pintar 3 obras |
| 4 | Script `tools/rz_galeria_sync.py` gerando PNG local (sem enviar) | Abrir os PNG gerados |
| 5 | Envio para a API do site + moderação + aba | Obra aparece no site depois de aprovada |
| 6 | Integração com o Lifestyle | Pintar pelo fluxo do Lifestyle |
| 7 | Extras: curtidas, concurso, RankingZ | — |

---

## 5. Perguntas em aberto (para o dono decidir)

1. Tamanho da tela: **32×32** fixo ou mais de um tamanho?
2. Quantas cores na paleta: 16 ou 32? A skill de arte libera mais?
3. A obra vai para o site **automaticamente** (com moderação) ou só quando o jogador escolhe "Enviar para a galeria"?
4. Limite de obras por jogador por dia.
5. Qual é o site e quem mantém a API?
6. Nome do mod: `RZ_Galeria`?

---

## 6. Riscos

- **Conteúdo ofensivo:** a moderação no site é obrigatória. No jogo, admin pode apagar uma obra (comando de admin).
- **Tamanho de `modData` em MP:** testar cedo (etapa 2).
- **Atualização do Lifestyle** pode quebrar o embrulho da etapa 6. Isolar a integração num arquivo só e usar `pcall`.
- **`mod_storage`:** se o `getFileWriter` for chamado de fora de um arquivo do próprio mod, o arquivo vai parar na pasta errada.
