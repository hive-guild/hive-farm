# KI offen nennen

Stand 23. Dezember 2026. Der erste Text steht in der [README](../../README.md) und am Ende der [CurseForge-Seite](https://www.curseforge.com/wow/addons/hive-farm). Die übrigen Texte sind Entwürfe.

„AI helped with code“ aus den bisherigen Vorlagen ist zu klein formuliert. In der öffentlichen Git-Historie stammen 91 von 121 Commits direkt von KI-Agenten. Wer nachschaut, sieht das sofort.

## Für README und CurseForge, ganz unten

Passt schon heute:

> **EN** Most of the code is written with AI tools. I decide what goes in and what stays out. If something looks wrong, tell me on GitHub.
>
> **DE** Der Code entsteht größtenteils mit KI-Tools. Was reinkommt und was nicht, entscheide ich. Wenn etwas nicht stimmt, schreib mir auf GitHub.

Erst verwenden, wenn du die aktuelle Version wirklich im Spiel getestet hast. 1.4.0 bis 1.5.2 liefen laut Status noch nie im echten Client:

> **EN** Most of the code is written with AI tools. I decide what goes in, and I farm with every release myself before it goes up.
>
> **DE** Der Code entsteht größtenteils mit KI-Tools. Was reinkommt, entscheide ich, und mit jeder Version farme ich selbst, bevor sie rausgeht.

Der zweite Satz ist ein Versprechen. Er gilt dann für jedes Release.

## Unter einem eigenen Beitrag

> **EN** I made the addon, mostly with AI tools. The numbers are from my own runs.
>
> **DE** Das Addon ist von mir, größtenteils mit KI-Tools gebaut. Die Zahlen sind aus meinen eigenen Runs.

Nur unter echten Messungen und selbst geschriebenem Text.

## Wenn jemand fragt, wie viel davon KI ist

Kurz antworten, nicht verteidigen: „Das meiste vom Code. Entscheiden und testen tu ich. Hast du einen Fehler gefunden?“ Das mit dem Testen nur schreiben, wenn es für die aktuelle Version stimmt.

# Antwort an den koreanischen Übersetzer

Am 23. Dezember 2026 als [Kommentar in Issue 1](https://github.com/hive-guild/hive-farm/issues/1#issuecomment-7996958041) gepostet, mit dem Inhalt von [koKR-1.5.1.lua](koKR-1.5.1.lua). Keine zweite Liste schicken, erst die Antwort abwarten.

Vor dem Einbau brauchen wir noch die Schrift: Inter, Big Shoulders und Barlow enthalten kein Hangul, und der Patch für `Media.lua` passt nicht mehr auf 1.5.1. Bis die Übersetzung zurück ist, möglichst keine Texte mehr ändern.
