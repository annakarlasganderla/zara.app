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

## Menu 🐾 (barra de menus)
Chamar a Zara · Seguir o mouse sempre · Dormir · Acordar · Brincar ·
Arrumar a Mesa agora · Desfazer última arrumação · Perguntar antes de arrumar ·
Verificar a Mesa sozinha · Arrumar quando tiver… (5/10/15/25 arquivos) · Tamanho · Sair

## Abrir sozinha ao ligar o Mac
Ajustes do Sistema → Geral → Itens de Início → `+` → escolha o Zara.app.

## Arquivos
- `assets/` sprite sheet (48×48 por quadro) + JSON das animações + prévia
- `src/draw_zara.py` gera o sprite sheet (python3 + Pillow)
- `src/main.swift` o app (comportamento, animação, menu)
- `src/organizer.swift` arrumação da Mesa e balão de fala
