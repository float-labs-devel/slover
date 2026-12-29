# Plano 27.01

Próximos passos do Slover sobre Slackware Current:

- **Repositório:** manter `PACKAGE REQUIRED` completo e validar a resolução de dependências do `slapt-get` no CI; publicar `slover-install` também no repositório.
- **Instalador:** testar o Slover installer em BIOS e UEFI no smoke test do QEMU; ampliar suporte a LUKS/LVM e discos múltiplos; traduzir o branding para pt-BR.
- **Pacotes curados:** navegador, codecs multimídia, NVIDIA e ferramentas de contêineres no repositório Slover.
- **Repositório de fontes:** `slapt-src`/`sbopkg` configurados para o SlackBuilds.org atual e testados na ISO.
- **Ferramentas:** ampliar `slover` (POSIX sh) com `doctor`, `snapshot` e `backup` mantendo códigos de saída e saída para pipes.
- **Documentação:** manter docs pt-BR/en e site sincronizados com cada release.
