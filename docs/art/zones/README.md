# Bilder für Instanzen

Die Zuordnung steht in [Instances.lua](../../../HIVEFarm/Instances.lua). Für die laufende Anzeige gelten die Instanz-ID aus WoW und ersatzweise der deutsche oder englische Name. Der Berg Hyjal in der offenen Welt erhält kein Raidporträt. Die Ruinen und der Tempel von Ahn’Qiraj haben eigene Texturen.

- Wo ein passendes Achievement-Bild vorhanden ist, referenziert HIVE Farm direkt die Textur des Forever-Clients. Die Dateinamen wurden mit der [öffentlichen Liste](https://github.com/wowdev/wow-listfile/blob/master/parts/interface.csv) und dem lokal installierten Client 1.60.1.71427 abgeglichen.
- Für Dungeons ohne solches Bild versucht der Client ein Modellporträt. In Textzeilen, beim Ausfall der Funktion und in der Offline-Vorschau wird eine statische Alternative verwendet. Die übrigen vorhandenen Zonenbilder dienen auch als Reserve.
- Die ersten drei Originale stammen aus der HIVE-Porträtsammlung vom 10.12.2026. **World of Warcraft: Forever 3D boss renders (Blizzard Entertainment), obtained via umbralmarket.com.** Die beiden Dungeon-Motive sind WoW-Modellansichten von Icy Veins. Die Prüfsummen beziehen sich auf die gespeicherten PNGs vor dem Zuschnitt. Die Bildrechte bleiben bei den jeweiligen Rechteinhabern.

| Datei | Motiv und Quelle | SHA-256 |
| --- | --- | --- |
| [barrow-deeps.png](barrow-deeps.png) | [Umbrinoth](https://umbralmarket.com/forever/art/boss-fig/umbrinoth.webp) | `7e3dc1785d499e1e3b06896951c6fb3980939441501125e5aa442bd4cdc499ae` |
| [hyjal-summit.png](hyjal-summit.png) | [The Wild King](https://umbralmarket.com/forever/art/boss-fig/the-wild-king.webp) | `e20e6cb840953daaa9816a1bd31eaa3dcc06225438a7e14330d265a26ab33bd6` |
| [onyxia.png](onyxia.png) | [Onyxia](https://umbralmarket.com/forever/art/boss-fig/onyxia.webp) | `a45255875ea245d3b0e7a1f8d2985bcca489ccfee7c9e168b39ca9508966347a` |
| [blackmaw-hold.png](blackmaw-hold.png) | [Elder Shaman Bloodmane](https://static.icy-veins.com/images/classic-plus/forever/dungeons/elder-shaman-bloodmane.webp) | `6a5971b51e2c8744cc1404fb6f1b51eb3376210a2f2fc9bf55df6425a6befa45` |
| [stratholme.png](stratholme.png) | [Baron Rivendare](https://static.icy-veins.com/images/classic-plus/forever/dungeons/baron-rivendare.webp) | `7b7b2f182ae65b3fe291784245af86af840819a2c13f49fb50050051f4a63ebc` |

`python3 -I tools/build_media.py` wählt den Ausschnitt pro Motiv, verkleinert auf 64×64 Pixel und passt für die fünf Porträts Helligkeit und Schärfe an. Für diese Motive wurde kein Bild generiert. Die lokalen Client-Texturen aus dem Cache der Offline-Vorschau sind kein Teil des Addon-Pakets.
