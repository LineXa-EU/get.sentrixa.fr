# NightWatch: the files of get.sentrixa.fr

Written by `scripts/release.sh` and published by `scripts/publish.sh` (SentriXaBackend): what
`curl -fsSL https://get.sentrixa.fr/install.sh | sudo sh` downloads, and `releases.json`, signed. The server of get.sentrixa.fr
pulls this repo and publishes it only if `releases.json` is signed by our release key and every file matches it. Do not edit by
hand: a change here is refused there.
