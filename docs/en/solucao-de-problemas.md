# Troubleshooting

| Symptom | Likely cause | Fix |
|---|---|---|
| Slackware Current download fails (404) | Wrong URL join or mirror down | Check `config/slackware-mirror` and run `bash scripts/01-fetch-slackware.sh`; the script uses `xargs -d '\n'` so the location/file pair is not split |
| `slapt-get --update` does not find the Slover repository | `slapt-getrc` lacks the Slover source or GitHub Pages is not published yet | Use `/etc/slapt-get/slapt-getrc` from `slover-repo` or copy `slapt-getrc` from https://float-labs-devel.github.io/slover/slapt-getrc |
| `slapt-get` reports a missing dependency | Package without `PACKAGE REQUIRED` or a name not in Slackware Current | Run `bash scripts/build-repo.sh` and check the field in `PACKAGES.TXT`; adjust `config/package-requires` |
| Slover installer does not start on the ISO | Slover installer was not built or Qt6/KF6/KPMcore are missing | Check `SLOVER_INSTALLER=1` for the edition and the `02-slackware-setup.sh` log; run `scripts/make-slover-pkgs.sh` |
| System does not boot after install | Missing GRUB/initrd or wrong UEFI/BIOS mode | Boot the live ISO, mount the root and run `/usr/lib/slover/slover-install-boot.sh` with `/target` mounted, or reinstall with Slover installer |
| `slover` exits with code 2 | Wrong command usage | See `slover help` or `man slover` |
| Service does not start at boot | Script not executable | `slover service enable NAME` (same as `chmod +x /etc/rc.d/rc.NAME`) |
| `slapt-src`/`sbopkg` fail to install | Missing `slapt-get` or stale cache | `sudo slapt-get --update && sudo slapt-get --install slapt-src sbopkg` |
| CI build fails downloading packages | Corrupt cache or mirror change | Clear the workflow cache and rerun; check the mirror `PACKAGES.TXT` |
| Repository page is stale | `build-repo.yml` did not run | Run `workflow_dispatch` in Actions or `bash scripts/build-repo.sh` locally |
