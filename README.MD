# To jest branch demo

## Multiplayer

Gra łączy się z serwerem z repozytorium [ttt-backend](https://github.com/trzeh/ttt-backend) (`bun install && bun run dev`, domyślnie port 8080).

- Adres serwera: ustawienie projektu `ttt/network/server_url` (domyślnie `ws://127.0.0.1:8080/game/`) albo argument `godot --path . -- --server=ws://adres:8080/game/`.
- Wersja webowa na stronie z HTTPS (np. itch.io) potrzebuje adresu `wss://`, czyli serwera za reverse proxy z certyfikatem. Ustaw go przed eksportem.
- Gra: host tworzy lobby i podaje kod, reszta (do 8 osób) dołącza. Wszyscy dostają w rundzie tę samą minigrę, wygrywa ostatni żywy turysta.

Test dwóch klientów z prawdziwym serwerem: `GODOT=/sciezka/do/godot BACKEND=../ttt-backend tests/run_e2e.sh`.
