# SonyConv

Liga-te ao Wi-Fi da **Sony A6000** e passa as fotos (e vídeos MP4) **originais** para a Galeria do iPhone, sem redimensionar e sem recomprimir.

O projeto tem duas versões:

| | Para quê | Onde ficam as fotos |
|---|---|---|
| **App iOS** (`ios/`) | iPhone / iPad | Diretamente na app **Fotos** (Galeria) |
| **Website local** (`web/`) | Mac, Windows ou Linux | Numa pasta do computador (`~/Pictures/SonyA6000`) |

## Como funciona (e porque a qualidade não se perde)

No modo **"Enviar p/ Smartphone"** a A6000 cria uma rede Wi-Fi (`DIRECT-xxxx:ILCE-6000`) e um servidor de fotos UPnP/DLNA em `http://192.168.122.1:64321/DmsRmtDesc.xml`. Para cada foto, a câmara oferece várias versões: miniatura, 2 MP e o **original**.

O SonyConv:

1. Lê a lista de fotos (`ContentDirectory/Browse`, com paginação e todas as pastas).
2. Escolhe sempre a versão original: a que tem `DLNA.ORG_CI=0` (não convertida). Se a câmara não indicar isso, escolhe o maior ficheiro ou a maior resolução.
3. Transfere o ficheiro e confirma o tamanho e o cabeçalho JPEG.
4. **iOS:** grava o ficheiro tal como chegou, com `PHAssetCreationRequest.addResource(with:fileURL:)`. Este método não descodifica nem volta a codificar a imagem, por isso o JPEG fica idêntico ao da câmara, com resolução total (6000×4000), EXIF e nome original (ex.: `DSC01234.JPG`). Não é usado `UIImage`, que recomprimiria a foto.

> **Limitações da própria câmara:** por Wi-Fi, a A6000 só envia **JPEG** e vídeos **MP4**. Os ficheiros **RAW (ARW)** e os vídeos **AVCHD/XAVC S** não são disponibilizados pela câmara por Wi-Fi. Fotografa em *RAW+JPEG* ou *JPEG Extra Fino* para teres o melhor JPEG possível.

---

## 1. App iOS

### Requisitos
- Um Mac com **Xcode 16** ou mais recente.
- iPhone com **iOS 16** ou mais recente.
- Um Apple ID. A conta gratuita chega, mas a app tem de ser reinstalada a cada 7 dias. Com a conta paga de programador dura 1 ano.

### Instalar no iPhone
1. Abre `ios/SonyConv.xcodeproj` no Xcode.
2. Seleciona o projeto **SonyConv**, depois o separador **Signing & Capabilities**, e em **Team** escolhe o teu Apple ID (*Add Account…* se ainda não estiver lá).
3. Se o Xcode disser que o *Bundle Identifier* já está em uso, muda `com.tomasbarbosa.sonyconv` para outro nome único.
4. Liga o iPhone ao Mac por cabo, escolhe-o lá em cima como destino e carrega em ▶︎ **Run**.
5. Na primeira vez, no iPhone: **Definições → Geral → VPN e gestão de dispositivos**, toca no teu Apple ID e escolhe **Confiar**. Em iOS 16 ou mais recente, também tens de ativar **Definições → Privacidade e segurança → Modo de programador**.

### A app
- **Câmara:** cinco capas desenhadas com caracteres, sempre a mexer: a sala vermelha e o rosto azul do AlbumBG, *Flower Boy* (Tyler, the Creator), *The New Abnormal* (The Strokes, de "Selfless") e *Alfredo 2* (Freddie Gibbs & The Alchemist, de "1995"). De 5 em 5 segundos os caracteres baralham-se e formam a capa seguinte, o nome da câmara e o botão **Ligar à câmara**. Depois de ligar aparecem as fotos, todas por selecionar.
  - **Toca numa foto** para a ver em grande (desliza para as outras e carrega em **Selecionar**), com a abertura, velocidade, ISO, distância focal, compensação e lente lidas dos metadados EXIF.
  - **Toca no círculo** do canto para a selecionar logo na grelha, ou usa **Todas** / **Nenhuma**.
- **Transferências:** o progresso e o estado de cada ficheiro (na fila, a transferir, na Galeria, erro). Os ficheiros com erro podem ser repetidos.
- **Definições:** como ligar, o endereço da câmara, o histórico e uma **demonstração** com fotos de exemplo (não grava nada na Galeria).

O design é um só: vidro fosco por cima das capas, e a cor de destaque acompanha a capa (vermelho na sala, azul no rosto).
As capas correm por trás da app inteira: nítidas na página Câmara e desfocadas nas outras.
O fundo é gerado a partir de `tools/capas_src.html` com `python3 tools/build_capas.py`.

### Usar
1. Na câmara: **MENU → Sem fios → Enviar p/ Smartphone → Selec. no Smartphone**.
2. No iPhone: **Definições → Wi-Fi** e escolhe a rede `DIRECT-…:ILCE-6000` (a palavra-passe aparece no ecrã da câmara).
3. Volta à app e carrega em **Ligar à câmara**. Na primeira vez o iOS pede acesso à **rede local**: carrega em **Permitir**.
4. Carrega em **Importar N novas** para passar tudo o que ainda não tens, ou seleciona fotos e carrega em **Importar N selecionadas**.

Tudo o que a app guarda vai para o álbum **A6000** da app Fotos. Para isso o iOS pede **acesso total** às fotografias. Com acesso limitado, as fotos ficam na Galeria, mas fora do álbum.

### Disparador
1. Na câmara: **MENU → Aplicação → Lista de aplicações → Smart Remote** (em inglês, *Smart Remote Embedded*).
2. Liga o iPhone ao Wi-Fi da câmara e carrega em **Ligar à câmara**. A app reconhece o modo e abre a imagem ao vivo.
3. Carrega no botão para fotografar. Se a câmara enviar a foto original, ela é guardada logo no álbum **A6000**. Se só enviar a versão reduzida (2 MP), a app não a guarda: importa a original mais tarde em *Enviar p/ Smartphone*.

Se a câmara não for encontrada, a app explica porquê (rede errada, permissão de rede local, modo da câmara) e mostra o botão **Abrir Wi-Fi**.

**Instalar:** o CI gera `SonyConv.ipa` (dentro do artefacto `SonyConv-ipa`), que se instala com o Sideloadly e qualquer Apple ID.

A app lembra-se do que já importaste (✓ na miniatura) para evitar duplicados. Se uma transferência falhar, a app tenta outra vez automaticamente. Se voltar a falhar, a foto continua selecionada para tentares de novo.

---

## 2. Website local (computador)

Só precisa do Python 3.8 ou mais recente, sem bibliotecas extra.

1. Liga o computador ao Wi-Fi `DIRECT-xxxx` da câmara, com a câmara em **Enviar p/ Smartphone**.
2. Corre:
   ```bash
   python3 web/sonyconv_web.py
   ```
3. O navegador abre em `http://127.0.0.1:8080`. Carrega em **Ligar / atualizar** e depois em **Transferir originais**.

Opções: `--out PASTA` (destino), `--port 8080`, `--camera URL` e `--no-browser`.

O site precisa de correr no computador porque um navegador não consegue falar diretamente com a câmara: ela não envia cabeçalhos CORS. O script em Python faz essa ponte.

---

## Testar sem a câmara

O `tools/mock_camera.py` simula a A6000: tem as mesmas rotas UPnP, as respostas vêm paginadas e cada foto tem três versões (miniatura, 2M e original de 6000×4000).

```bash
pip install pillow
python3 tools/mock_camera.py --port 64321 --dir /tmp/originais
```

Para simular o disparador: `python3 tools/mock_camera.py --remote-only --remote-port 61000` (junta `--remote-2m` para enviar só a versão reduzida).

Depois:

- **Website:**
  ```bash
  python3 web/sonyconv_web.py --camera http://127.0.0.1:64321/DmsRmtDesc.xml
  ```
- **Testes do núcleo Swift** (no Mac ou Linux):
  ```bash
  SONYCONV_MOCK_URL=http://127.0.0.1:64321/DmsRmtDesc.xml swift test
  ```
- **Linha de comandos:**
  ```bash
  swift run sonyconv-cli http://127.0.0.1:64321/DmsRmtDesc.xml ./SonyA6000
  ```

Para confirmar que os ficheiros transferidos são idênticos aos originais, compara os `sha256sum` das duas pastas.

O workflow `.github/workflows/ci.yml` faz tudo isto automaticamente e compila a app iOS no Xcode (simulador e iPhone).

## Estrutura

```
ios/
  SonyConv.xcodeproj
  Info.plist              permissões (rede local, Fotos, HTTP para a câmara)
  SonyConv/
    Core/                 protocolo UPnP/DLNA, escolha do original, transferência e verificação (Foundation pura)
    App/                  interface SwiftUI e gravação na Galeria (Photos)
    Assets.xcassets
web/sonyconv_web.py       website local
tools/mock_camera.py      simulador da câmara
Package.swift             compila e testa o Core fora do Xcode e gera o sonyconv-cli
Tests/                    testes unitários e ponta-a-ponta
```

## Resolução de problemas

- **"Não foi possível contactar a câmara"**
  - Confirma que estás ligado ao Wi-Fi `DIRECT-…` e que a câmara mostra o ecrã de espera de ligação.
  - Em **Definições → Privacidade → Rede local**, confirma que o SonyConv está ativado.
- **A lista aparece vazia:** na câmara, usa **Selec. no Smartphone**. Com "Selec. neste disp.", só aparecem as fotos que escolheste na câmara.
- **A câmara desliga o Wi-Fi:** a A6000 fecha a ligação ao fim de algum tempo parado. Volta a escolher "Enviar p/ Smartphone" e carrega em **Atualizar lista**.
- **Outra câmara Sony:** o endereço pode ser alterado nas Definições da app. A maioria das Sony usa o mesmo endereço.
