# Zara — desktop pet para Mac

Uma cachorrinha em pixel art que vive na sua tela.

## Como instalar
1. Abra o Terminal nesta pasta.
2. Se nunca instalou as ferramentas de desenvolvedor: `xcode-select --install`
3. Rode `./build.sh`
4. Abra com `open Zara.app` (ou arraste o Zara.app para Aplicativos).

## O que ela faz
- Anda, corre, senta, pula, brinca, se espreguiça e dorme em cima do Dock.
- Persegue o cursor quando você mexe o mouse perto dela (pula se ele estiver um pouco acima).
- Clique nela: ela pula ou brinca e solta um coração. Três cliques rápidos = crise de alegria.
- Clique e arraste para pegar a Zara no colo; solte e ela cai de volta no chão.
- Se estiver dormindo, um clique a acorda (ela se espreguiça).
- Fica sempre por cima das janelas, sem janela visível, e o clique atravessa as áreas transparentes.

## Arrumar a Mesa
A cada 5 minutos a Zara dá uma olhada na Mesa (Desktop). Se tiver 10 ou mais arquivos soltos,
ela vai até o meio da tela, senta e pergunta num balão se pode arrumar.
Se você deixar, ela sai correndo de um lado pro outro guardando cada arquivo numa pasta:

Imagens · Capturas de Tela · Documentos · Planilhas · Apresentações · Vídeos · Áudios ·
Compactados · Instaladores · Código · Outros

Regras de segurança:
- Só mexe em arquivos soltos na Mesa. Pastas e apps ficam onde estão.
- Não mexe em downloads em andamento nem em arquivos alterados no último minuto.
- Nunca apaga nada; se já existir um arquivo com o mesmo nome, ela renomeia para "nome (2)".
- Menu 🐾 → "Desfazer última arrumação" devolve tudo para a Mesa.
- Se você responder "Agora não", ela só pergunta de novo depois de 1 hora.

Na primeira vez, o macOS vai pedir permissão para a Zara acessar a pasta Mesa. Clique em Permitir.

## Pomodoro com a Zara
Menu 🐾 → **Começar foco**. A Zara vai para um canto da tela e fica sentadinha (às vezes tira uma soneca)
enquanto você foca: não corre atrás do cursor nem arruma a Mesa. O tempo que falta aparece na barra de menus (🐾 24:59).
Quando o foco acaba, toca um som e começa a pausa: ela pula de alegria e passa a brincar e correr pela tela (🎾 04:59).
No fim da pausa ela pergunta se vocês voltam a focar. A cada 4 focos vem uma pausa longa.
Se você clicar nela durante o foco, ela pede silêncio e mostra quanto falta.

## Vários monitores
Com monitores lado a lado, a Zara passeia por todos eles: atravessa de uma tela para a outra andando ou correndo,
e se o chão do outro monitor for mais baixo, ela pula para baixo. Se um monitor for desconectado, ela volta para a tela principal.
Dá para desligar em Preferências → Geral.

## Preferências
Menu 🐾 → **Preferências…** (⌘,) abre uma janela em SwiftUI com 4 abas:
- **Geral:** tamanho, velocidade, correr atrás do cursor, seguir o mouse sempre, passear por todos os monitores e abrir junto com o Mac (macOS 13+).
- **Mesa:** verificar sozinha, perguntar antes de arrumar e a partir de quantos arquivos soltos.
- **Pomodoro:** duração do foco e das pausas, pausa longa a cada N focos, som e focos concluídos hoje.
- **Sobre.**

## Menu 🐾 (barra de menus)
Chamar a Zara · Seguir o mouse sempre · Dormir · Acordar · Brincar ·
Começar foco · Pular para a próxima etapa · Parar Pomodoro ·
Arrumar a Mesa agora · Desfazer última arrumação · Preferências… · Sair

## Abrir sozinha ao ligar o Mac
Ajustes do Sistema → Geral → Itens de Início → `+` → escolha o Zara.app.

## Arquivos
- `assets/` sprite sheet (48×48 por quadro) + JSON das animações + prévia
- `src/draw_zara.py` gera o sprite sheet (python3 + Pillow)
- `src/main.swift` o app (comportamento, animação, monitores, menu)
- `src/settings.swift` configurações salvas (fonte única para o app e a janela de Preferências)
- `src/preferences.swift` janela de Preferências em SwiftUI
- `src/pomodoro.swift` lógica do Pomodoro (focos, pausas e ciclos)
- `src/organizer.swift` arrumação da Mesa e balão de fala
