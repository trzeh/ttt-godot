# To jest branch demo

## Multiplayer

Nie trzeba stawiać serwera. Gracze łączą się bezpośrednio (WebRTC), a gra tego, kto stworzył lobby, liczy rundy.

- Host tworzy lobby i podaje kod, reszta (do 8 osób) dołącza. Wszyscy dostają w rundzie tę samą minigrę, wygrywa ostatni żywy turysta.
- Do skojarzenia graczy służy darmowy, publiczny serwer PeerJS (`ttt/network/signaling_url`). Gra przez niego nie przechodzi, ale bez niego nie da się dołączyć.
- Host musi mieć kartę z grą na wierzchu: przeglądarka wstrzymuje grę w ukrytej karcie. Gdy host wyjdzie, gra kończy się dla wszystkich.
- W części sieci (np. komórkowych lub firmowych) bezpośrednie połączenie się nie uda, bo nie ma serwera TURN.
- Działa w wersji przeglądarkowej. Wersja na komputer potrzebowałaby dodatku [webrtc-native](https://github.com/godotengine/webrtc-native).

Test dwóch graczy w Chromium (wymaga Node, Playwright i szablonów eksportu web): `GODOT=/sciezka/do/godot tests/run_e2e.sh`.
