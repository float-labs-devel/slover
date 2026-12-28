# Propósito e filosofia

**Português** | [English](en/proposito.md)

O Floatix GNU/Linux é uma distribuição Linux para qualquer pessoa. É fácil de testar, de instalar e de configurar. Tem identidade própria e deixa você escolher como o sistema inicia.

A base é o Devuan Excalibur (Debian 13 sem systemd). O Floatix não troca a base: atualizações de segurança, kernels, KDE Plasma 6, Firefox ESR e PipeWire continuam vindo do Devuan e do Debian. O Floatix só acrescenta um repositório APT próprio, assinado, com os pacotes do projeto, ferramentas simples e algumas versões recompiladas de pacotes do upstream com patches (versão `+floatixN`).

## Ideias do projeto

1. **Você escolhe o init.** SysVinit é o padrão. O runit fica a um comando de distância com `floatix-init`. A entrada normal do GRUB sempre inicia o SysVinit, então escolher outro init nunca deixa o sistema sem boot. O systemd não é necessário em nenhum momento.
2. **Nada quebra a base.** Só entram fontes oficiais (Devuan) e o repositório assinado do Floatix. Não há mistura com `testing` ou `sid`, nem `curl | sh`, nem repositório sem assinatura.
3. **Tudo passa pelo APT.** As mudanças do Floatix são pacotes `.deb` locais, registrados pelo dpkg. O único arquivo que gera conflito é `/etc/os-release`, e ele é trocado com `dpkg-divert`. Nada é sobrescrito sem registro.
4. **Fácil para todo mundo.** A maior parte das tarefas está na Sucuri, com texto simples e botões grandes. Os temas Floatix Breath e Breeze (claro e escuro) trocam na hora, sem sair da sessão. As ferramentas usam Python e GTK 3 com o tema nativo, e sempre mostram o comando antes de executar.
5. **Suporte a hardware.** Firmware e drivers (NVIDIA, Broadcom, Mesa/Vulkan, impressoras, Bluetooth, scanners, bateria de notebook) são instalados quando você precisa, pela Sucuri.
6. **Leve e sem rastreamento.** KDE Plasma 6 sem pacotes extras que ninguém pediu: tema Floatix Breath (base Manjaro Breath) e SDDM Breeze, loja KDE Discover leve (só APT), sem o conjunto PIM, sem snap, sem telemetria e sem Flatpak pré-instalado. O sistema é ajustado para PCs de 10 a 15 anos e notebooks modestos: zram com lz4 em 75% da RAM, ajustes de memória, `zswap.enabled=0 nowatchdog`, Baloo desligado, drivers para placas antigas e módulos de teclado e touchpad de MacBook no initramfs.
7. **Atualizar sem reinstalar.** O `floatix-migrate` leva uma instalação existente à versão atual: atualiza os pacotes, garante o repositório assinado e sincroniza o desktop sem apagar arquivos nem preferências.
8. **Serve para qualquer país e idioma.** O padrão é neutro (inglês, teclado US e UTC); o idioma, o teclado e o fuso horário são escolhidos no instalador ou nas Configurações. As ferramentas falam inglês neutro e português (pt-BR). A Sucuri oferece **Work and documents** (LibreOffice, fontes compatíveis com Word, HomeBank, KeePassXC, PDF Arranger, qpdf, OCRmyPDF, Tesseract, Simple Scan e Poppler) para qualquer país, sem prender o sistema a um só lugar. Os aplicativos que o Debian não traz, como ONLYOFFICE e Zoom, entram pelo Flathub com um clique, sem depender de site de terceiros.

## O que o Floatix não é

- Não é um fork do Debian. Os pacotes continuam vindo do Devuan e do Debian.
- Não é uma distribuição rolling release. Ele segue o Excalibur estável e os backports (prioridade 100, só se você quiser).
- Não obriga usar um init nem snap. A loja é o KDE Discover, com APT; o Flatpak é opcional.
- A chave privada que assina o repositório nunca fica no git. Ela está guardada como secret do GitHub Actions.
