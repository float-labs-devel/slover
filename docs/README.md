# Documentação do Clover GNU/Linux

- [Propósito e filosofia](proposito.md)
- [Recursos](features.md)
- [Versões (27.01.0~alfa, esquema AA.MM.x)](versoes.md)
- [Plano 27.01, série 26.12 ativa e próximo LTS 27.06](roadmap-27.01.md)
- [Equipe e créditos](creditos.md)
- [Arquitetura e pacotes](arquitetura.md)
- [Build da ISO e testes](build.md)
- [Repositório APT e rebuilds upstream](repositorio-apt.md)
- [CI/CD (GitHub Actions)](ci-cd.md)
- [Perfil da organização clover-devel](../org-profile/profile/README.md)
- Site oficial (repositório separado): https://clover-devel.github.io/site/
- [Solução de problemas](solucao-de-problemas.md)

Comandos rápidos:

```bash
central-clover                 # Sucuri (Python + GTK 3)
clover-look light|dark|breeze|breeze-dark
clover-init status|list|set sysvinit|runit
clover-wallpaper-sync          # papel de parede do Plasma no SDDM
clover-migrate --check         # versão atual e estado do repositório
clover-doctor --text
scripts/check-release.sh       # confere a versao antes de lancar
clover-upgrade-27.01           # Desktop/Lite: atualiza para 27.01 alfa (Summit LTS fica no 26.12.32)
clover-services
clover-rescue
clover-help
clover-conky list             # presets Conky e Clonky (wrapper: conky-manager2)
clover-snapshot --text        # resumo do Clover Snapshot
clover-snapshot --dry-run     # plano da ISO personalizada
clover-liquorix status        # estado do repositorio/kernel Liquorix
clover-power status           # perfis de energia (power-profiles-daemon)
clover-power set power-saver  # balanced | power-saver | performance
clover-thermal status         # temperatura, ventoinhas e Wi-Fi (MacBook/Broadcom)
sudo clover-thermal apply     # aplica o ajuste termico
clover-install
clover-update
yogurt search app              # Yogurt: APT + Flatpak + Homebrew + AM
yogurt install gh:owner/repo   # release GitHub/GitLab -> .deb -> APT
yogurt-gui                     # Yogurt GUI (GTK 3, Pamac/Shelly style)
```
