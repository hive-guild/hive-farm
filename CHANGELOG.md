# Changelog

## 1.17.0

### English

- Damaged armor and weapons (for example after a Spirit Healer resurrection) now preview and confirm at their actual reduced vendor sell price instead of failing confirmation.
- Opening clams and containers from the HUD now deducts the container cleanly even when fast-loot addons empty it right away, preventing duplicate counting and missing effective rates.
- Pausing in combat before dying to exit a dungeon no longer disqualifies the run from best times, route comparisons and Die Mine unless you resume or gain new activity while paused.
- Fixed rare alerts getting stuck or mixing units when switching directly between rares, targeting a mouseover rare in combat, seeing a second rare nameplate, or returning to a skipped dungeon rare after a minute.
- Added Korean names for all Forever dungeons, Barrow Deeps, capital cities and the instance-cap denial message; bossless aborted runs no longer overwrite older best times.
- Manual vendor sales past a full 12-slot buyback of identical stacks now confirm reliably, and the vendor tooltip hides the leftover stack count while waiting for confirmation.
- Reduced frame spikes and background work after combat, during large AoE loot bursts, in 40-player raids, while scrolling Stats, and alongside BootyBayBroker.

### Deutsch

- Beschädigte Rüstungen und Waffen (etwa nach einer Wiederbelebung beim Geistheiler) werden beim Händler jetzt mit ihrem tatsächlichen Verkaufspreis angeboten und zuverlässig als verkauft bestätigt.
- Muscheln und andere Behälter über den HUD-Knopf werden auch mit Fast-Loot-Addons sauber abgezogen, sodass sie nicht doppelt zählen oder die effektive Rate blockieren.
- Wer im Kampf vor einem Sterbe-Reset pausiert und die Instanz direkt verlässt, verliert den Run nicht mehr für Bestzeiten, Routen und Die Mine, solange er nicht fortgesetzt wird.
- Fehler bei Rare-Warnungen behoben: direkte Zielwechsel zwischen Rares, Anvisieren im Kampf nach Maus-Sichtung, eine zweite Rare-Plakette und doppelte Alarme für übersprungene Dungeon-Rares.
- Koreanische Spielnamen für alle Forever-Instanzen, die Barrow Deeps, Hauptstädte und das Instanzlimit ergänzt; abgebrochene Runs ohne Boss überschreiben keine älteren Bestzeiten mehr.
- Manuelle Verkäufe über zwölf identische Rückkauf-Stapel hinaus werden jetzt erkannt, und der Händler-Tooltip zeigt beim Warten auf die Bestätigung keine irreführende Restzahl mehr.
- Deutlich weniger Rechenlast nach Kämpfen, bei großem Flächen-Loot, in 40er-Raids, beim Scrollen der Statistik und zusammen mit BootyBayBroker.

### 한국어

- 영혼의 치유사 부활 등으로 내구도가 줄어든 장비도 상점에서 실제 감소된 판매가로 표시되고 정상적으로 판매가 확인됩니다.
- 빠른 전리품 애드온이 조개나 상자를 바로 비워도 HUD 열기 버튼이 용기를 정확히 차감해 중복 집계와 시간당 효율 누락을 막습니다.
- 던전 종료를 위해 전투 중 일시 정지한 뒤 바로 퇴장하면 다시 이어서 진행하거나 추가 활동이 생기지 않는 한 최고 기록, 경로 비교, Die Mine 집계에서 제외되지 않습니다.
- 희귀 몬스터 간 직접 대상 전환, 전투 중 마우스오버 대상 지정, 두 번째 희귀 이름표 등장, 1분 뒤 던전 희귀 재알림에서 발생하던 오류를 수정했습니다.
- 모든 Forever 던전, 지하굴, 대도시, 입장 제한 메시지의 한국어 이름을 추가했고 보스 없이 중단된 회차가 이전 최고 기록을 덮어쓰지 않도록 고쳤습니다.
- 동일한 묶음으로 재구매 칸 12개가 가득 찬 뒤의 수동 판매도 정상 확인되며, 상점 확인 대기 중 툴팁에 남은 수량이 잘못 표시되지 않습니다.
- 전투 종료, 대규모 광역 전리품 획득, 40인 공격대, 통계 스크롤, BootyBayBroker 사용 시 발생하는 프레임 부하를 크게 줄였습니다.

## 1.16.0

### English

- A silver dragon and a chime alert you to nearby rares in dungeons, raids and the open world. Click the alert to target the rare. If the dragon appears on a health bar, click the bar. The portrait stays with your target.
- Drag the alert to move it. Farm remembers the spot. Under **Options → Alerts → Rare mobs**, you can place it before you find a rare, change the sound or mute it.
- At 5/5, the larger timer shows the estimated wait. When a slot opens, a quiet tone plays and a single line shows the change from 5/5 to 4/5.
- A delayed vendor confirmation no longer triggers a false “Nothing sold” message.
- The minimap icon now matches the size of HIVE Combat and Guild Tools, including in EllesmereUI.

### Deutsch

- Ein silberner Drache und ein heller Ton weisen dich in Instanzen und in der offenen Welt auf Rares hin. Klick auf den Hinweis, um den Rare ins Ziel zu nehmen. Siehst du den Drachen an einer Lebensleiste, klick auf die Leiste. Das Porträt bleibt am Ziel.
- Zieh den Hinweis dorthin, wo du ihn haben möchtest. Farm merkt sich die Position. Unter **Optionen → Hinweise → Rare Mobs** kannst du ihn vorab platzieren und den Ton ändern oder ausschalten.
- Bei 5/5 zeigt ein größerer Timer die geschätzte Wartezeit. Wird ein Platz frei, hörst du einen kurzen, leisen Ton und siehst den Wechsel von 5/5 auf 4/5 in einer Zeile.
- Bestätigt der Händler den Verkauf mit etwas Verzögerung, bleibt die falsche Meldung „Nichts verkauft“ aus.
- Das Minimap-Symbol ist wieder so groß wie bei HIVE Combat und Guild Tools, auch in EllesmereUI.

### 한국어

- 던전, 공격대, 야외에서 근처에 희귀 몬스터가 있으면 은빛 용 문양과 함께 맑은 알림음이 울립니다. 알림을 클릭해 대상을 지정하세요. 용 문양이 생명력 막대 옆에 뜨면 막대를 클릭하세요. 선택한 대상의 생명력 막대에는 초상화가 남습니다.
- 알림을 드래그하면 다음에도 그 위치에 표시됩니다. **옵션 → 알림 → 희귀 몬스터**에서 미리 위치를 정하거나 알림음을 바꾸고 끌 수 있습니다.
- 입장 횟수가 5/5에 도달하면 예상 대기 시간이 더 크게 표시됩니다. 다시 입장할 수 있게 되면 작은 소리와 함께 5/5에서 4/5로 바뀐 횟수가 한 줄로 표시됩니다.
- 상점 판매 확인이 늦어져도 아무것도 판매하지 않았다는 잘못된 메시지가 뜨지 않습니다.
- EllesmereUI에서도 미니맵 아이콘 크기가 HIVE Combat 및 Guild Tools와 같아졌습니다.

## 1.15.1

### English

- Hover over Zul'Farrak in **Stats** to see the runs, gold and average gold per hour you share with your guild in **Die Mine**.
- Starting with this update, complete Zul'Farrak runs still count on first sync even after they leave your 20 most recent runs.
- Guild Tools can pick up a run if your guild roster loads after you enter but before your first pull.

### Deutsch

- Im Tooltip von Zul’Farrak unter **Statistik** siehst du, wie viele Runs, Gold und Gold pro Stunde für dich in **Die Mine** zählen.
- Ab diesem Update zählen beim ersten Teilen auch vollständige ZF-Runs, die aus den letzten 20 Runs herausfallen.
- Lädt die Gildenliste erst nach dem Betreten von Zul’Farrak, zählt der erste Run mit, solange sie vor dem ersten Pull da ist.

### 한국어

- **통계**에서 줄파락에 마우스를 올리면 **Die Mine**을 통해 길드에 공유하는 회차 수, 골드, 시간당 평균 골드를 확인할 수 있습니다.
- 이번 업데이트부터는 처음 공유할 때 최근 20회 기록에서 밀려난 줄파락 완료 기록도 합산됩니다.
- 줄파락에 입장한 뒤에 길드 명단이 불러와져도 첫 전투 전에 로딩이 끝나면 첫 회차부터 집계됩니다.

## 1.15.0

### English

- Choose a custom HUD font under **Options → Look**, including WoW's built-in fonts and any font registered in LibSharedMedia. The main window stays on HIVE's default font so menus remain easy to read.
- Set any custom gold threshold (1–10,000g) for valuable drop alerts under **Options → Drop alerts**.

### Deutsch

- Unter **Optionen → Aussehen** lässt sich jetzt eine eigene HUD-Schriftart wählen – inklusive der Spielschriften und aller Schriften aus LibSharedMedia. Das Hauptfenster bleibt auf der HIVE-Standardschrift, damit Menüs immer lesbar bleiben.
- Unter **Optionen → Drop-Meldung** kannst du jetzt jeden beliebigen Goldbetrag (1–10.000g) als Schwelle für wertvolle Drops eintragen.

### 한국어

- **옵션 → 외형**에서 HUD 글꼴을 직접 고를 수 있습니다. 기본 게임 글꼴은 물론 LibSharedMedia에 등록된 글꼴도 함께 표시되며, 설정 창은 항상 기본 글꼴을 유지합니다.
- **옵션 → 전리품 알림**에서 고가치 전리품 알림 기준을 원하는 골드 금액(1~10,000g)으로 직접 입력할 수 있습니다.

## 1.14.4

### English

- When you click **Sell loot** at a vendor, Farm now includes bind-on-pickup recipes you looted during the session, even without an auction price.

### Deutsch

- **Beute verkaufen** nimmt jetzt auch seelengebundene Rezepte aus deiner Session mit, selbst ohne AH-Preis.

### 한국어

- 이번 세션에서 얻은 획득 시 귀속 제조법은 경매장 시세가 없어도 **전리품 판매** 목록에 포함됩니다.

## 1.14.3

### English

- Zul'Farrak best-hour tracking for Guild Tools ("Die Mine") now survives the 5/hour instance lockout wait and breaks longer than 15 minutes, and records the completed hour once 60 real minutes have passed even if you stop after your runs or log back in later.

### Deutsch

- Die beste Stunde in Zul’Farrak für Guild Tools („Die Mine“) übersteht jetzt die Wartezeit am 5/h-Instanzlimit und Pausen über 15 Minuten. Sobald 60 echte Minuten vergangen sind, wird sie auch dann gewertet, wenn du nach deinen Runs aufhörst und erst später wieder einloggst.

### 한국어

- HIVE Guild Tools("Die Mine")의 줄파락 최고 1시간 기록이 시간당 5회 인던 제한 대기나 15분이 넘는 휴식에도 초기화되지 않습니다. 60분이 지나면 회차를 마치고 멈추거나 나중에 다시 접속해도 기록이 반영됩니다.

## 1.14.2

### English

- You can move with the Farm menu open. Clicking outside the gold goal field saves it in both the menu and the HUD. Press Enter or click **Apply** to save a custom price.
- Long lists of price rules load faster. Farm also does less work when you loot several items or coins at once.
- Disabled price sources no longer overwrite saved prices when you log in on a bank alt.
- Loot alerts now respect your quality filter and the price of each item variant while WoW loads item data.
- The loot tooltip updates the disenchant profit while you hover, even when you change equipment sets.
- After a buyback, Farm counts the next manual sale correctly even if the vendor list updates late.
- **Reset** follows changes in group leadership immediately.
- While a reset question is open, disenchanting an item or starting a new session on an alt now preserves the correct value of the previous run.

### Deutsch

- Du kannst mit offenem Farm-Menü laufen. Ein Klick neben das Goldziel speichert es im Menü und im HUD. Eigene Preise bestätigst du mit Enter oder **Setzen**.
- Lange Listen mit Preisregeln laden schneller. Wenn du mehrere Gegenstände oder Münzen auf einmal lootest, muss Farm weniger rechnen.
- Beim Einloggen auf dem Banktwink überschreiben abgeschaltete Preisquellen keine gespeicherten Preise mehr.
- Lootmeldungen beachten deinen Qualitätsfilter und den Preis der jeweiligen Itemvariante auch dann, wenn WoW die Daten noch lädt.
- Der Tooltip in der Lootliste zeigt Änderungen am Entzauberungsgewinn sofort an, auch beim Wechsel des Ausrüstungssets.
- Nach einem Rückkauf zählt Farm den nächsten manuellen Verkauf auch dann richtig, wenn der Händler seine Liste verspätet aktualisiert.
- **Reset** reagiert sofort, wenn der Gruppenleiter wechselt.
- Solange die Rückfrage zum Reset offen ist, bleibt der Wert des letzten Runs beim Entzaubern und bei **Neu** auf dem Twink korrekt.

### 한국어

- Farm 메뉴를 열어 둔 채로 이동할 수 있습니다. 메뉴와 HUD에서 목표 골드 입력란 밖을 클릭하면 새 목표가 저장됩니다. 직접 입력한 가격은 Enter 키를 누르거나 **적용**을 클릭해 저장하세요.
- 가격 규칙이 많아도 목록이 더 빨리 표시됩니다. 아이템이나 돈을 한꺼번에 여러 번 획득할 때도 계산량이 줄었습니다.
- 은행용 부캐로 접속해도 꺼 둔 시세 출처가 저장된 가격을 덮어쓰지 않습니다.
- WoW가 아이템 정보를 불러오는 동안에도 전리품 알림에 최소 등급과 아이템 옵션별 가격이 반영됩니다.
- 장비 세트를 바꾸면 마우스를 옮기지 않아도 전리품 툴팁에 표시되는 마력 추출 예상 수익이 바로 바뀝니다.
- 상인에게서 아이템을 되산 뒤 목록이 늦게 갱신돼도 다음에 직접 판매한 금액이 정확히 집계됩니다.
- 파티장이 바뀌면 **초기화** 버튼에 바로 반영됩니다.
- 인던 초기화 여부를 묻는 창이 떠 있을 때 마력 추출을 하거나 부캐로 **새 세션**을 시작해도 이전 회차의 수익이 정확히 유지됩니다.

## 1.14.1

### English

- If your second account resets the dungeon while your farmer is offline, HIVE Farm now notices on the first login. It used to give up when your group took a few seconds to load.
- Farm no longer ignores the group leader's messages because of their surname, which kept the automatic count from working.
- Logging back in without a reset no longer asks about one, as long as the group leader stays online and also runs 1.14.1 or later.

### Deutsch

- Setzt dein zweiter Account den Dungeon zurück, während dein Farmer offline ist, merkt HIVE Farm das jetzt gleich beim ersten Einloggen. Bisher gab es auf, wenn deine Gruppe ein paar Sekunden zum Laden brauchte.
- Farm ignoriert die Nachrichten des Gruppenleiters nicht mehr wegen seines Nachnamens. Daran ist das automatische Zählen bisher gescheitert.
- Loggst du ohne Reset wieder ein, fragt Farm nicht mehr danach, solange der Gruppenleiter online bleibt und auch 1.14.1 oder neuer nutzt.

### 한국어

- 앵벌 캐릭터가 접속을 끊은 사이 두 번째 계정으로 인던을 초기화하면, 이제 첫 접속에서 바로 알아차립니다. 전에는 파티 정보가 몇 초 늦게 불러와지면 확인을 포기했습니다.
- 파티장 이름에 성이 있어도 파티장이 보낸 메시지를 더 이상 무시하지 않습니다. 이 문제로 자동 집계가 되지 않았습니다.
- 파티장이 계속 접속해 있고 1.14.1 이상을 쓰면, 초기화 없이 다시 접속했을 때 더 이상 초기화 여부를 묻지 않습니다.

## 1.14.0

### English

- Before you start a session, the compact tile hides the empty loot list and disabled **New** button so **Start** spans the full width.
- Empty lists no longer show cartoon illustrations, alert icons use native WoW icons or flat HIVE glyphs, and generated dungeon portraits are replaced with native WoW icons (keeping only the five 3D boss renders).
- Confirmation and action prompts (**Delete?**, **Sure?**, **Add to offer**, **Apply**) now use a dark fill with a thin colored border, and the Disenchant and Combine skip button now uses **›** instead of **×**.
- Split view drops the redundant fifth gold figure, and the gold-goal tooltip is shorter.
- On the micro bar, the 5/5 **Denied** label aligns cleanly, run recaps keep the run duration and the Sul'thraze cooldown shows `0:30` instead of `30s`.
- First-login tour now shows one **Show HUD** button and a **Menu** link.
- The settings tab is now **Options** and the stats heading is **Stats**. Rarely changed HUD and price controls sit under collapsible sections while keeping all saved settings, combat click-through is always on, enchanter-only switches stay hidden on other characters, **Vendor** is pinned at the bottom of price sources, and **Sessions** drops the duplicate **With waits** column.
- The vendor review popup lets you toggle **All** or **None** per group and shows clearer selection totals like `+5s`.
- Left-clicking or right-clicking an item in session loot opens the price menu (now with a one-click **Ignore** button), deleting an item rule offers a 5-second **Undo**, and Shift-clicking links the item in chat like everywhere else in WoW.
- Tooltips are shorter across the addon, text mismatches in English, German and Korean are fixed, and Korean titles use proper spacing.
- Restart WoW completely once after updating so the updated icon sheet loads cleanly. A `/reload` isn't enough for that.

### Deutsch

- Solange keine Session läuft, blendet die Kachel den leeren Beute-Block und das ausgegraute **Neu** aus, sodass **Start** über die volle Breite geht.
- Leere Listen verzichten auf Deko-Illustrationen, Meldungen nutzen echte WoW-Icons oder flache HIVE-Symbole, und generierte Dungeon-Bilder sind durch echte WoW-Icons ersetzt (geblieben sind nur die fünf 3D-Boss-Renders).
- Rückfragen und Aktionsknöpfe (**Löschen?**, **Sicher?**, **Ins Angebot**, **Setzen**) tragen jetzt eine dunkle Fläche mit feinem Rand, und der Überspringen-Knopf beim Entzaubern und Kombinieren nutzt jetzt **›** statt **×**.
- Die Aufschlüsselung streicht den doppelten fünften Goldwert, und der Tooltip am Goldziel ist kürzer.
- In der Micro-Leiste sitzt die 5/5-Anzeige bei abgewiesenem Eintritt bündig, der Run-Rückblick behält die Laufzeit, und der Sul'thraze-Cooldown zeigt `0:30` statt `30s`.
- Die Tour beim ersten Login zeigt jetzt nur noch **HUD anzeigen** und einen Link zum **Menü**.
- Der Einstellungsreiter heißt jetzt **Optionen**, die Überschrift der **Statistik** einfach **Statistik**. Seltene HUD- und Preis-Schalter liegen eingeklappt eine Ebene tiefer (alle gespeicherten Einstellungen bleiben erhalten), Durchklicken im Kampf ist immer aktiv, Verzauberer-Schalter bleiben bei anderen Berufen ausgeblendet, **Händler** steht fest unten in den Preisquellen, und unter **Sessions** fällt die doppelte Spalte **Mit Wartezeit** weg.
- Im Prüf-Popup beim Händler wählst du Gruppen direkt mit **Alle** oder **Keine** an und siehst den Betrag klarer (etwa `+5s`).
- Links- und Rechtsklick auf ein Item in der Session-Beute öffnen beide das Preismenü (jetzt mit **Ignorieren**-Knopf), gelöschte Item-Regeln lassen sich 5 Sekunden lang **Rückgängig** machen, und Shift-Klick verlinkt das Item wie gewohnt im Chat.
- Tooltips im gesamten Addon sind kürzer, Textabweichungen auf Deutsch, Englisch und Koreanisch sind behoben, und koreanische Überschriften haben saubere Abstände.
- Starte WoW nach dem Update einmal ganz neu, damit die aktualisierten Icons sauber laden. Ein `/reload` reicht dafür nicht.

### 한국어

- 세션을 시작하기 전에는 요약창에서 빈 전리품 영역과 비활성 **새 세션** 버튼을 숨겨 **시작** 버튼이 전체 너비를 채웁니다.
- 빈 목록의 만화풍 그림과 알림용 클립아트를 빼고 WoW 기본 아이콘과 단색 HIVE 심볼을 쓰며, 생성형 던전 초상화를 WoW 기본 아이콘으로 교체했습니다(3D 보스 렌더 5개만 유지).
- 확인 및 실행 버튼(삭제, 확인, 판매 목록 추가, 적용)을 어두운 바탕과 얇은 테두리로 바꾸고, 마력 추출·합치기 건너뛰기 버튼 아이콘을 **×**에서 **›**로 바꿨습니다.
- 세부 금액 표시에서 중복된 다섯 번째 골드 수치를 빼고 골드 목표 툴팁을 줄였습니다.
- 미니 바에서 5/5 입장 거부 표시의 정렬을 바로잡고, 회차 요약에 소요 시간을 유지하며, 술트라제 재사용 대기시간을 `30s` 대신 `0:30`으로 표시합니다.
- 첫 접속 안내를 **HUD 표시** 버튼 하나와 **메뉴** 링크로 간소화했습니다.
- 설정 탭 이름을 **옵션**으로, 통계 제목을 **통계**로 바꿨습니다. 자주 쓰지 않는 HUD 및 가격 설정은 접이식 항목으로 옮겼고(저장된 설정은 그대로 유지), 전투 중 클릭 통과는 항상 켜져 있으며, 마법부여가 없는 캐릭터에게는 마력 추출 전용 스위치를 숨기고, 가격 출처 맨 아래에 **상점**을 고정했으며 **세션** 목록의 중복된 **대기 포함** 열을 제거했습니다.
- 상점 판매 검토 팝업에 묶음별 전체 선택/해제 버튼과 더 알아보기 쉬운 합계 표시(`+5s` 등)를 추가했습니다.
- 세션 전리품 목록에서 아이템을 좌클릭하거나 우클릭하면 가격 메뉴가 열리고(**제외** 버튼 추가), 삭제한 아이템 규칙은 5초 동안 **실행 취소**할 수 있으며, Shift+클릭은 WoW 기본 동작대로 채팅창에 아이템을 링크합니다.
- 애드온 전반의 툴팁을 줄이고 영어, 독일어, 한국어 문구 불일치와 한국어 제목의 띄어쓰기를 수정했습니다.
- 변경된 아이콘 시트가 제대로 불러와지도록 업데이트 후 WoW를 한 번 완전히 종료한 뒤 다시 실행해 주세요. `/reload`만으로는 적용되지 않습니다.

## 1.13.0

### English

- If you log out inside a dungeon and reset it on a second account, HIVE Farm counts the new visit when you log back in. This happens automatically if the group leader runs 1.13.0 or later; otherwise Farm asks once while the leader is online outside the dungeon.

### Deutsch

- Loggst du im Dungeon aus und setzt über einen zweiten Account zurück, zählt HIVE Farm den neuen Besuch beim Einloggen mit. Nutzt der Gruppenleiter auch 1.13.0 oder neuer, passiert das automatisch; sonst fragt Farm kurz nach, solange der Gruppenleiter online und außerhalb des Dungeons ist.

### 한국어

- 인던 안에서 접속을 끊고 두 번째 계정으로 초기화해도 다시 접속하면 HIVE Farm이 새 입장을 집계합니다. 파티장도 1.13.0 이상을 쓰면 자동으로 처리되고, 아니면 파티장이 인던 밖에 접속해 있을 때 한 번 물어봅니다.

## 1.12.0

### English

- With HIVE Guild Tools 0.12.0 or later, you can share your Zul'Farrak gold, time, runs and best hour under **Guild → Rankings → Die Mine** (on by default from Guild Tools 0.13.4).
- First sync checks your last 20 saved runs and counts only complete Zul'Farrak runs from this character; your best hour starts fresh.
- Restart WoW completely once after updating so the new files load.

### Deutsch

- Mit HIVE Guild Tools ab 0.12.0 kannst du Gold, Farmzeit, Runs und deine beste Stunde in Zul'Farrak unter **Guild → Rankings → Die Mine** teilen (ab 0.13.4 standardmäßig an).
- Beim ersten Teilen prüft Farm die letzten 20 gespeicherten Runs und zählt nur vollständige Zul'Farrak-Runs dieses Charakters; die beste Stunde startet neu.
- Starte WoW nach dem Update einmal komplett neu, damit die neuen Dateien laden.

### 한국어

- HIVE Guild Tools 0.12.0 이상에서 줄파락 골드, 파밍 시간, 회차, 한 시간 최고 기록을 **Guild → Rankings → Die Mine**에서 공유할 수 있습니다(0.13.4부터 기본 켜짐).
- 처음 공유할 때 최근 기록 20개 중 현재 캐릭터의 완료된 줄파락 기록만 반영하며, 한 시간 최고 기록은 새로 측정합니다.
- 새 파일을 불러오려면 업데이트 후 WoW를 완전히 종료한 뒤 다시 실행하세요.

## 1.11.0

### English

- Text and icons stay sharp at any UI scale, and text lines up with the icons beside it across the HUD and window.
- **Start** and **Resume** are now calm buttons with a green play icon and thin border instead of red, and a thin line under the compact header shows active (green) or paused (orange).
- On the tile, run time and the gap to your best share one line with a progress bar and a trophy for your best time.
- **Stats** now lists your first visits before enough runs exist to compare routes, adds comparison bars and lets you filter to **Safe gold only**.
- Custom item prices preview the total for your unsold stack, and dragging an item onto the list shows its icon and name before you drop it.
- First login lets you try both HUD layouts in a sample Scholomance run without changing your session.
- Right-click page arrows to jump to the start or end, and scrolling down your loot list holds your spot when new drops arrive.
- Fixed misclicks when a list shifts under the cursor, stale vendor clicks across **New**, and delayed potion costs.
- Restart WoW completely once so the new icons and fonts load. A `/reload` isn't enough for that.

### Deutsch

- Schrift und Icons bleiben bei jeder UI-Größe scharf und sitzen in HUD und Fenster auf einer Höhe.
- **Start** und **Weiter** sind nicht mehr rot, sondern ruhig mit grünem Play-Symbol und feinem Rand; eine dünne Linie unter dem Kopf der Kachel zeigt aktiv (grün) oder pausiert (orange).
- Auf der Kachel stehen Laufzeit und Abstand zur Bestzeit jetzt in einer Zeile mit Fortschrittsbalken und Pokal.
- **Statistik** zeigt erste Besuche einzeln, vergleicht Raten mit Balken und blendet mit **Nur sicheres Gold** Schätzungen aus.
- Eigene Item-Preise zeigen sofort den Gesamtwert deiner unverkauften Stücke, und beim Ziehen aus der Tasche siehst du Icon und Name vor dem Ablegen.
- Beim ersten Login kannst du beide HUDs in einem Scholomance-Beispiel ausprobieren, ohne deine Session zu ändern.
- Ein Rechtsklick auf Seitenpfeile springt an Anfang oder Ende, und beim Scrollen in der Beuteliste bleibst du bei neuen Drops an derselben Stelle.
- Behoben sind Fehlklicks bei springenden Listen, hängende Händlerklicks nach **Neu** und verspätete Trankkosten.
- Starte WoW einmal ganz neu, damit die neuen Icons und Schriften laden. Ein `/reload` reicht dafür nicht.

### 한국어

- 어떤 UI 크기에서도 글자와 아이콘이 선명하게 유지되고, HUD와 창에서 글자와 아이콘 높이가 맞습니다.
- **시작**과 **재개** 버튼은 빨간색 대신 차분한 바탕에 초록색 재생 아이콘과 얇은 테두리로 바뀌었고, 요약창 상단 아래 가는 선이 진행 중(초록)과 일시 정지(주황)를 표시합니다.
- 요약창에서 회차 시간과 최고 기록 차이가 진행 막대 및 트로피와 함께 한 줄에 표시됩니다.
- **통계**에서 경로 비교 전 첫 방문들을 하나씩 보여 주고, 비교 막대와 **확정액만** 필터를 추가했습니다.
- 사용자 지정 가격을 입력하면 팔지 않은 수량의 합계를 미리 보여 주며, 가방에서 아이템을 끌어올 때 놓기 전에 아이콘과 이름을 확인할 수 있습니다.
- 첫 접속 시 스칼로맨스 예시 회차로 두 HUD를 미리 써 볼 수 있고, 진행 중인 세션은 바뀌지 않습니다.
- 페이지 화살표를 우클릭하면 처음이나 끝으로 이동하며, 전리품 목록을 내려 보는 중 새 아이템이 들어와도 위치가 유지됩니다.
- 목록이 움직일 때 다른 줄이 눌리는 문제, **새 세션** 전에 시작한 상점 판매 클릭, 아이템 정보 지연 시 물약 비용 누락을 수정했습니다.
- 새 아이콘과 글꼴을 불러오려면 WoW를 한 번 완전히 종료한 뒤 다시 실행해 주세요. `/reload`만으로는 적용되지 않습니다.

## 1.10.3

### English

- With an auction scan two days old or more, recipes, crafting materials and other loot that isn’t a weapon or armor stayed in your bags, even when that scan showed the auction house wasn’t worth it. Those now show up in the vendor offer, while anything that looked worth auctioning stays with you.

### Deutsch

- War dein AH-Scan mindestens zwei Tage alt, blieben Rezepte, Handwerksmaterialien und andere Beute außer Waffen und Rüstung in der Tasche, selbst wenn sich das AH laut diesem Scan nicht gelohnt hat. Die stehen jetzt im Verkaufsangebot beim Händler, und was sich im AH gelohnt hat, bleibt weiter bei dir.

### 한국어

- 경매장 검색 결과가 이틀 이상 지나면, 제조법이나 전문 기술 재료처럼 무기와 방어구가 아닌 전리품은 그 시세로 경매에 올릴 이유가 없어도 가방에 남아 있었습니다. 이제 이런 전리품은 상점 판매 목록에 나오고, 경매에 올릴 만했던 아이템은 그대로 남겨 둡니다.

## 1.10.2

### English

- When you compare routes in **Stats**, the dungeon’s icon now sits next to its name at the top. It’s the same one you see in the spot list.

### Deutsch

- Wenn du in der **Statistik** die Routen eines Dungeons vergleichst, steht oben neben seinem Namen jetzt auch sein Icon. Es ist dasselbe wie in der Liste deiner Spots.

### 한국어

- **통계**에서 인던 경로를 비교할 때 이제 위쪽의 인던 이름 옆에 아이콘도 보입니다. 장소 목록에 있는 것과 같은 아이콘입니다.

## 1.10.1

### English

- With an older auction scan, the loot list in the window could show **AH!** even though HIVE Farm had counted the vendor price, say for a recipe. It now says **Vendor**, and your gold was right all along.

### Deutsch

- War dein AH-Scan schon etwas älter, stand in der Lootliste im Fenster manchmal **AH!**, obwohl HIVE Farm den Händlerpreis gezählt hat, etwa bei einem Rezept. Jetzt steht dort **Händler**, und deine Goldwerte haben die ganze Zeit gestimmt.

### 한국어

- 경매장 검색 결과가 오래되면 제조법처럼 상점가로 계산한 아이템에도 창의 전리품 목록에 **경매!** 표시가 붙을 때가 있었습니다. 이제는 **상점**으로 표시되며, 골드 금액은 처음부터 정확했습니다.

## 1.10.0

### English

- HIVE Farm now uses Korean on Korean WoW clients, from the loot list to dungeon routes and vendor offers. Thanks to the community for the translation.

### Deutsch

- Wer WoW auf Koreanisch spielt, sieht jetzt auch die Lootliste, den Routenvergleich und das Händlerangebot auf Koreanisch. Danke für die Übersetzung aus der Community.

### 한국어

- 한국어 클라이언트에서 전리품 목록, 인던 경로 비교, 상점 판매 목록을 비롯한 모든 메뉴가 한국어로 표시됩니다. 번역을 보내 주셔서 감사합니다.

## 1.9.0

### English

- **Dungeon routes** — Click a dungeon in **Stats** to compare loot per run and gold per hour. After three fully priced runs on a route, you’ll see how it fares on active time and at five runs an hour.
- **Last entry** — At 4/5, hover over the instance count after a reset. If you have a clear shortcut and a longer route, you’ll see how much each would leave you waiting if you started now.
- **Past sessions** — **With waits** includes travel and time between runs. Older sessions keep their original rate.

### Deutsch

- **Routen** — Klick in der **Statistik** auf einen Dungeon. Sobald für eine Route drei Runs mit allen Preisen vorliegen, siehst du die Beute pro Run und Gold pro Stunde, einmal für die aktive Zeit und einmal mit dem 5er-Limit.
- **Letzter Eintritt** — Fahr bei 4/5 nach dem Reset mit der Maus über den Instanzzähler. Wenn die Abkürzung und die lange Route eindeutig sind, siehst du, wie lange du nach jeder Route warten müsstest, wenn du jetzt loslegst.
- **Letzte Sessions** — In der Spalte **Mit Wartezeit** zählen auch die Wege und die Zeit zwischen den Runs mit. Ältere Sessions behalten ihre bisherige Rate.

## 1.8.0

### English

- **First login** — Pick a layout and choose **Show & start** to count loot right away. **Show HUD** leaves the timer stopped.
- **HUD** — At 5/5 the micro bar shows the estimated wait. Before you delete junk, both layouts show the item name and stack size.
- **Vendor** — Gear that could be older now has its own section above loot with no AH price. Check the stacks you want to add to this visit’s offer. Selling still takes a separate click.
- **Runs and stats** — Hover over a recent run to see the bosses you killed. A × marks runs you left out of best times. The totals above the list cover all your farms, even when you filter by dungeon.
- **Settings** — Loot sorting and the drop threshold appear when you use them. Price addons you don’t have are tucked away under **Not installed**.

### Deutsch

- **Erster Login** — Wähl dein HUD und leg mit **Einblenden & starten** gleich los. Mit **Einblenden** bleibt die Uhr stehen.
- **HUD** — Bei 5/5 zeigt die Micro-Leiste die geschätzte Wartezeit. Bevor du Plunder löschst, siehst du in beiden Ansichten Name und Stückzahl.
- **Händler** — Ausrüstung mit unklarer Herkunft steht jetzt über der Beute ohne AH-Preis. Hake an, was für diesen Besuch ins Angebot soll. Prüfe das Angebot, bevor du verkaufst.
- **Runs und Statistik** — Unter **Letzte** siehst du im Tooltip, welche Bosse du gelegt hast. Ein × markiert Runs, die du aus der Bestzeitwertung genommen hast. Die Gesamtwerte oben gelten auch beim Instanzfilter für alle Gebiete.
- **Einstellungen** — Sortierung und Fundgrenze erscheinen, wenn du die Beuteliste oder die Fundmeldung einschaltest. Fehlende Preis-Addons findest du unter **Nicht installiert**.

## 1.7.0

### English

- **BootyBayBroker** — Choose it under **Prices** to use its auction prices. HIVE Farm leaves locked items alone even if you get prices elsewhere. Older versions of BootyBayBroker need an update before HIVE Farm can check locks and offer bag actions.
- **Loot** — With **Newest** selected, another drop of the same item moves its stack to the top without sorting the whole list again. A burst of loot updates the open stats page in one go.
- **Auto-pause** — If the HUD fails to load, your session can still pause when you leave a dungeon. Your data bar keeps updating too.

### Deutsch

- **BootyBayBroker** — Unter **Preise** kannst du jetzt BootyBayBroker als Quelle für AH-Preise wählen. Gesperrte Items lässt HIVE Farm in Ruhe, auch wenn du deine Preise woanders holst. Kann deine Version die Sperren noch nicht melden, brauchst du für die Taschenaktionen ein Update von BootyBayBroker.
- **Beute** — Bei **Neueste** rückt ein Stapel mit jedem weiteren Drop nach oben, ohne dass die ganze Liste neu sortiert wird. Die offene Statistik aktualisiert sich bei mehreren gleichzeitigen Drops nur einmal.
- **Auto-Pause** — Die Auto-Pause beim Verlassen der Instanz funktioniert jetzt auch dann, wenn das HUD beim Login ausfällt. Die Databar zeigt weiter den aktuellen Wert an.

## 1.6.2

### English

- **Dungeon runs** — Step outside and come back without a reset, and your run picks up where you left off. Loot and boss kills from both parts count. Time outside stays off the clock.
- **First pull** — With auto-start on, the first drops and boss kills count even when the map takes a moment to load.
- **Best times** — Cutting a run short no longer sets a record for your no-boss route after a streak of boss runs. Restoring a run counts it toward its route again.
- **Gold per hour** — For the first minute you see your gold and time. Runs show loot before costs. Repairs and consumables come out of your session total if you have deductions on.
- **Prices** — If your auction addon has no price yet, the next matching drop after a minute triggers another check. Past sessions flag missing prices, even in chat.
- **Stats** — Removing a spot leaves the same time and costs whether you press **New** before or after.

### Deutsch

- **Instanzen** — Gehst du ohne Reset wieder rein, läuft die Uhr da weiter, wo du aufgehört hast. Beute und Bosse aus beiden Teilen zählen für denselben Run.
- **Erster Pull** — Mit Autostart zählen die ersten Drops und Bosse auch dann, wenn die Karte noch lädt.
- **Bestzeiten** — Auch nach vielen Bossruns zählt ein kurzer Abbruch nicht mehr als Rekord für deine Route ohne Bosse. Nimmst du einen Run wieder in die Wertung, zählt er zusammen mit den anderen Runs derselben Route.
- **Gold pro Stunde** — In der ersten Minute siehst du erst mal Gold und Zeit. Beim Run steht der Wert vor Kosten. Reparaturen und Verbrauch ziehst du auf Wunsch von der Session ab.
- **Preise** — Fehlt der AH-Preis, prüft HIVE Farm ihn noch mal, sobald das Item nach mindestens einer Minute wieder droppt. Offene Preise siehst du auch in früheren Sessions und beim Teilen.
- **Statistik** — Löschst du einen Spot, entfallen seine Farmzeit und der entsprechende Anteil der Kosten. Das klappt auch vor dem Klick auf **Neu**.

## 1.6.1

### English

- **Zul'Farrak** — When combining the swords pays more, HIVE Farm keeps both out of the sell and disenchant lists, even if you hit **New** between drops.
- **Disenchanting** — If you disenchant an old helm and immediately sell an identical drop, your session now counts the gold from the sale. The dust stays out of your loot.
- **HUD** — If a button can't hide automatically in combat, it stays hidden until the next successful check.

### Deutsch

- **Zul'Farrak** — Lohnt sich das Kombinieren, bleiben beide Schwerter beim Verkaufen und Entzaubern außen vor. Das klappt auch, wenn du zwischen den Drops auf **Neu** klickst.
- **Entzaubern** — Entzauberst du deinen alten Helm und verkaufst gleich darauf den gleichen Helm aus deiner Beute, zählt jetzt das Gold vom Händler. Der Staub bleibt aus der Beuteliste.
- **HUD** — Lässt sich ein Knopf im Kampf nicht automatisch ausblenden, bleibt er bis zur nächsten erfolgreichen Prüfung verborgen.

## 1.6.0

### English

- **Fair best times:** A quick trip for two bosses no longer beats your full run. HIVE Farm learns which bosses you usually kill in a dungeon, and only runs with all of them count. Extra rares don't matter.
- **Separate routes:** Farm the same shortcut three times at a similar pace and it gets its own best time. Your full run keeps its record.
- **You have the last word:** Click a run under **Session → Recent** and it no longer counts as a best time. Click again to bring it back.
- **Your old best times stay** until you've done two comparable runs on the same route.

### Deutsch

- **Faire Bestzeiten:** Ein kurzer Abstecher für zwei Bosse schlägt deinen vollen Run nicht mehr. HIVE Farm merkt sich, welche Bosse du in einer Instanz normalerweise legst, und nur Runs mit allen davon zählen. Zusätzliche Rares stören nicht.
- **Eigene Zeiten für Kurzrouten:** Läufst du dieselbe Abkürzung dreimal ähnlich schnell, bekommt sie ihre eigene Bestzeit. Dein voller Run behält seinen Rekord.
- **Du hast das letzte Wort:** Klick unter **Session → Letzte** auf einen Run, und er zählt nicht mehr als Bestzeit. Noch ein Klick holt ihn zurück.
- **Deine alten Bestzeiten bleiben**, bis du zweimal eine vergleichbare Route gelaufen bist.

## 1.5.7

### English

- **Item names are back after a login:** The loot list could come up with icons and gold but no names. The names are there right away now. If WoW hasn't loaded its fonts yet, the list waits a moment and then shows up complete.
- **Names for new items too:** An item your game sees for the first time shows its real name straight away.

### Deutsch

- **Itemnamen sind nach dem Login wieder da:** In der Lootliste standen manchmal nur Icons und Gold, die Namen fehlten. Jetzt sind sie sofort da. Hat WoW seine Schriften noch nicht geladen, wartet die Liste kurz und erscheint dann komplett.
- **Namen auch bei neuen Items:** Sieht dein Spiel ein Item zum ersten Mal, steht gleich der richtige Name da.

## 1.5.6

### English

- **Tooltips in combat:** Point at your loot, gold per hour, the run timer or your instances in the middle of a fight. A tooltip that's already open stays open when you pull.
- **More of the HUD in combat:** Sort the loot list, open it up, scroll it or close the HUD without waiting for the fight to end.
- **Your clicks still reach the game:** Turning the camera and picking a target work right through the rest of the HUD, as before. **HUD → Click-through in combat** controls it.

### Deutsch

- **Tooltips auch im Kampf:** Fahr mitten im Kampf über deine Beute, dein Gold pro Stunde, die Run-Uhr oder deine Instanzen. Ist ein Tooltip schon offen, bleibt er beim Pull offen.
- **Mehr vom HUD im Kampf:** Sortier die Lootliste, klapp sie auf, scroll darin oder schließ das HUD, ohne das Kampfende abzuwarten.
- **Deine Klicks landen weiter im Spiel:** Kamera drehen und Ziele anklicken geht wie bisher durch den Rest des HUD hindurch. Einstellen kannst du das unter **HUD → Im Kampf durchklickbar**.

## 1.5.5

### English

- **New keeps going inside a dungeon:** Press **New** in the middle of a run and the fresh session counts your loot right away. Until now it stopped and waited for **Start**. If you had paused yourself, it still waits for you, unless **Start in instances** is on.
- **Clearer hint:** If only the dungeon timer is running, the HUD now tells you to press **Start** to count your loot.

### Deutsch

- **Neu läuft im Dungeon gleich weiter:** Klickst du mitten im Run auf **Neu**, zählt die frische Session deine Beute sofort. Bisher blieb sie stehen und wartete auf **Start**. Hast du selbst pausiert, wartet sie weiterhin auf dich, außer **In Instanzen automatisch starten** ist an.
- **Klarerer Hinweis:** Läuft nur die Dungeon-Uhr, sagt dir das HUD jetzt, dass du für deine Beute auf **Start** klicken musst.

## 1.5.4

### English

Your gold per hour can now live in your data bar, and the loot tooltip shows you the item first.

- **Data bar support:** Use XIV Databar Continued, EllesmereUI or another bar with LibDataBroker plugins? Pick **HIVE Farm** in its settings and your gold per hour stands right there. Point at it for the session, click it for the HUD or the menu. In XIV Databar, turn on the **DataBrokers** module and HIVE Farm in it.
- **Item stats right away:** Point at an item in the loot list and you get WoW's own tooltip. Under it stand the value, how many you looted, when, and where the price comes from.
- **Compare with your gear:** Hold **Shift** to see it next to what you're wearing.
- **The sell button tells you why:** If a click at the merchant sells nothing, chat now says what got in the way.

### Deutsch

Dein Gold pro Stunde passt jetzt auch in deine Databar, und der Tooltip der Lootliste zeigt dir zuerst das Item.

- **Für deine Databar:** Nutzt du XIV Databar Continued, EllesmereUI oder eine andere Leiste mit LibDataBroker-Plugins? Wähl dort **HIVE Farm** aus, dann steht dein Gold pro Stunde direkt in der Leiste. Fahr drüber für die Session, klick für das HUD oder das Menü. Bei XIV Databar schaltest du dafür das Modul **DataBroker** und darin HIVE Farm ein.
- **Itemwerte sofort da:** Fahr in der Lootliste über ein Item und du siehst den Tooltip von WoW. Darunter stehen der Wert, wie viele du geplündert hast, wann das war und woher der Preis kommt.
- **Mit deiner Ausrüstung vergleichen:** Halte **Shift**, dann siehst du daneben, was du gerade trägst.
- **Der Verkaufsknopf sagt, was los ist:** Verkauft ein Klick beim Händler nichts, steht jetzt im Chat, woran es lag.

## 1.5.3

### English

A small one for your eyes.

- **Sharper text:** WoW moves small letters to whole pixels, which left little gaps inside words. The font is now made for that, so words hold together and the letters are a touch stronger.
- **Restart WoW once** to see it, a `/reload` isn't enough for a font.

### Deutsch

Ein kleines Update für deine Augen.

- **Schärfere Schrift:** WoW schiebt kleine Buchstaben auf ganze Pixel, dadurch entstanden kleine Lücken mitten im Wort. Die Schrift ist jetzt genau dafür gebaut: Wörter halten zusammen, und die Buchstaben sind etwas kräftiger.
- **Starte WoW einmal neu**, dann siehst du sie. Für eine Schrift reicht ein `/reload` nicht.

## 1.5.2

### English

The clock now knows when you're farming, and the loot list got calmer.

- **Restart WoW once:** This update adds new files, so a `/reload` isn't enough.
- **Out means pause:** When you leave an instance, the session pauses and goes on by itself in the next one. A corpse run still counts. If you'd rather count the time between runs too, turn off **HUD → Pause by itself**.
- **No more starts in the middle of nowhere:** Riding out of town or coming back from AFK no longer starts a dungeon session out in the world. If you farm in the open world, your session goes on with the first drop after a rest. A click on **Resume** counts out there too.
- **Sorting:** A small icon next to **Loot** shows the order of the list. Click it to switch between value and newest.
- **New drops:** Instead of bright green, a soft shimmer fades out after a few seconds.
- **Late rolls:** An item you win during the loading screen no longer gets lost for the merchant button when you land in town.

### Deutsch

Die Uhr weiß jetzt, wann du farmst, und die Lootliste ist ruhiger geworden.

- **WoW einmal neu starten:** Mit dem Update kommen neue Dateien dazu, ein `/reload` reicht deshalb nicht.
- **Draußen ist Pause:** Verlässt du eine Instanz, pausiert die Session und läuft in der nächsten von selbst weiter. Der Weg zurück zur Leiche zählt weiter mit. Soll auch die Zeit zwischen den Runs zählen, schalte **HUD → Automatisch pausieren** aus.
- **Kein Start mehr mitten in der Welt:** Reitest du aus der Stadt oder kommst aus dem AFK zurück, läuft eine Instanz-Session draußen nicht mehr einfach los. Farmst du in der offenen Welt, geht es nach einer Ruhepause mit dem ersten Drop weiter. Ein Klick auf **Weiter** gilt auch draußen.
- **Sortierung:** Ein kleines Icon neben **Beute** zeigt die Reihenfolge der Liste. Ein Klick wechselt zwischen Wert und Neueste.
- **Neue Drops:** Statt knallgrün gibt es einen sanften Schimmer, der nach ein paar Sekunden ausblendet.
- **Späte Würfelgewinne:** Gewinnst du ein Item im Ladebildschirm und landest in der Stadt, fehlt es nicht mehr beim Händler-Knopf.

## 1.5.1

### English

Three small fixes for the new loot list.

- **New drops:** If your mouse rests on the last row, a drop from further down now waits and lights up once you move away.
- **Scrolling:** The list stays put when you change the price of the item at the top. In German, the value of the hidden items no longer disappears while you scroll.

### Deutsch

Drei kleine Korrekturen für die neue Lootliste.

- **Neue Drops:** Liegt deine Maus auf der letzten Zeile, wartet ein Drop von weiter unten jetzt und leuchtet auf, sobald du die Maus wegziehst.
- **Scrollen:** Die Liste bleibt stehen, wenn du den Preis des obersten Items änderst. Und der Wert der übrigen Items verschwindet beim Scrollen nicht mehr.

## 1.5.0

### English

The loot list in the HUD now adds up the same items, puts the most valuable first and is on from the start.

- **Restart WoW once:** This update adds a new file, so a `/reload` isn't enough.
- **Loot list:** Every item gets one row, with its count next to the name and the value of all of them on the right. The update turns the list on once for everyone. If you'd rather not have it, switch it off under **HUD → Loot list** and it stays off.
- **Your order:** The most valuable item comes first. Click **by value** above the list to put the newest drops on top, or choose it under **HUD → Sort by**.
- **New drops light up:** For a few seconds you see what just came in, like **+4**. If the item ranks further down, it borrows the last row for that time.
- **The rest at a glance:** Instead of just **More**, the list tells you how many items it isn't showing and what they're worth, expanded too.
- **New tooltip:** Point at an item for a large icon, the total, how it adds up and where the price comes from. Hold **Shift** for WoW's own tooltip.

### Deutsch

Die Lootliste im HUD rechnet gleiche Items jetzt zusammen, zeigt das Wertvollste zuerst und ist von Anfang an dabei.

- **WoW einmal neu starten:** Mit dem Update kommt eine neue Datei dazu, ein `/reload` reicht deshalb nicht.
- **Lootliste:** Jedes Item bekommt eine Zeile. Die Anzahl steht am Namen, rechts der Wert für alle zusammen. Das Update schaltet die Liste einmal bei allen ein. Magst du sie nicht, schalte sie unter **HUD → Lootliste** aus, dann bleibt sie auch aus.
- **Deine Reihenfolge:** Oben steht das Wertvollste. Ein Klick auf **nach Wert** über der Liste holt die neuesten Drops nach oben. Das geht auch unter **HUD → Sortieren nach**.
- **Neue Drops leuchten auf:** Ein paar Sekunden lang siehst du, was gerade dazukam, zum Beispiel **+4**. Steht das Item weiter unten, leiht es sich so lange die letzte Zeile.
- **Der Rest auf einen Blick:** Statt nur **Mehr** steht dort jetzt, wie viele Items noch fehlen und was sie wert sind, auch bei aufgeklappter Liste.
- **Neuer Tooltip:** Fahr mit der Maus über ein Item und du siehst ein großes Icon, den Gesamtwert, die Rechnung dahinter und woher der Preis kommt. Mit gehaltener **Shift-Taste** kommt der Tooltip von WoW.

## 1.4.2

### English

With repairs in play, the earnings split, tooltips and tiles now add up. And a few slips from 1.4.1 are fixed.

- **Earnings split:** With **HUD → Earnings split** on, the two parts now add up to your session value. Repairs and consumables come off the safe part, or off your looted gold when nothing is estimated. If that isn't enough to cover them, it goes below zero.
- **Tooltips:** Repairs and consumables now sit right under your safe gold, down to the copper, with what's left at the end. Past sessions and the minimap button show it the same way.
- **Session and Stats:** The tiles at the top add up with costs too. If you sold loot you filtered out, **Received** now says how much of it isn't counted. In **Stats**, the costs stay visible while a price is still missing.
- **Start in instances:** If you pressed Start yourself, WoW turning you away at the door no longer resets your session. And a session taken back at the door stays on **Ready**.
- **Prices:** With TSM, aux or Auctioneer, new drops could sit on an old vendor price for a long time. Once WoW has loaded another new item, your next drop of the same kind counts at the current price again.
- **In dungeons:** Fixed a possible error every second when WoW hides your AFK status from addons.
- **Sul'thraze:** Your two-hander also comes back when WoW empties the main hand a moment before the sword lands in the off-hand. And if you take the sword off yourself, your old weapon stays in the bag.

### Deutsch

Auch mit Reparaturkosten gehen Aufschlüsselung, Tooltips und Kacheln jetzt auf. Dazu sind ein paar Patzer aus 1.4.1 behoben.

- **Aufschlüsselung:** Ist **HUD → Aufschlüsselung** an, ergeben die beiden Teile jetzt genau deinen Sessionwert. Reparaturen und Verbrauch gehen vom sicheren Teil ab, oder vom geplünderten Gold, wenn nichts geschätzt ist. Reicht das nicht, steht dort ein Minus.
- **Tooltips:** Reparaturen und Verbrauch stehen jetzt direkt unter deinem sicheren Gold, aufs Kupfer genau, und darunter, was übrig bleibt. Bei früheren Sessions und am Minimap-Knopf ist das genauso.
- **Session und Statistik:** Auch die Kacheln oben gehen mit Kosten auf. Hast du ausgefilterte Beute verkauft, steht bei **Erhalten** jetzt dabei, wie viel davon nicht mitzählt. In der **Statistik** bleiben die Kosten sichtbar, solange noch ein Preis fehlt.
- **In Instanzen automatisch starten:** Hast du selbst auf Start gedrückt, setzt eine Abweisung am Eingang deine Session nicht mehr zurück. Und eine dort zurückgenommene Session bleibt auch auf **Bereit**.
- **Preise:** Mit TSM, aux oder Auctioneer konnten neue Drops lange auf einem alten Händlerpreis sitzen bleiben. Hat WoW ein weiteres neues Item geladen, zählt der nächste gleiche Drop jetzt wieder zum aktuellen Preis.
- **Im Dungeon:** Ein möglicher Fehler im Sekundentakt ist behoben, wenn WoW deinen AFK-Status vor Addons versteckt.
- **Sul'thraze:** Deine Zweihandwaffe kommt auch dann zurück, wenn WoW die Haupthand schon leert, bevor das Schwert in der Nebenhand steckt. Und legst du das Schwert selbst ab, bleibt die alte Waffe in der Tasche.

## 1.4.1

### English

A deep pass under the hood so HIVE Farm stays light during heavy loot bursts, raid chat and long dungeon sessions. Everything looks and works the same, just noticeably snappier.

- **Lighter HUD and menus:** The HUD — especially the micro bar — and open window tabs now only update what actually changed instead of redrawing every second, using far less memory while you play.
- **Smarter bag checks:** When WoW tells us which bag changed, HIVE Farm checks only that bag instead of going through every slot, and falls back to a full check whenever anything looks off. Openables, junk, disenchant, Sul'thraze combines and vendor offers all share one pass.
- **Faster loot, prices and vendor receipts:** Unrelated party and raid loot is skipped straight away, item prices aren't looked up twice during the same drop, and manual vendor sales keep unchanged bag slots instead of rebuilding them every time.
- **Autostart on refused instances:** If you turned on **HUD → Start in instances** and WoW refuses entry after the loading screen, an empty auto-started session now goes cleanly back to **Ready**.
- **Consistent session totals:** The **New** tooltip in the window now shows the net session value (matching the HUD), and estimated session values now carry the `*` mark in `/hf status` and both **New** tooltips.

### Deutsch

Ein tiefer Durchgang unter der Haube, damit HIVE Farm auch bei großen Loot-Wellen, Raid-Chat und langen Dungeon-Sessions federleicht bleibt. Optik und Bedienung bleiben genau gleich — nur spürbar reaktionsschneller.

- **Leichteres HUD und Menü:** Das HUD — vor allem die Micro-Leiste — und offene Fenster-Reiter aktualisieren nur noch, was sich wirklich geändert hat, statt jede Sekunde alles neu zu zeichnen. Das spart im laufenden Betrieb deutlich Speicher.
- **Gezieltere Taschen-Prüfung:** Meldet WoW, welche Tasche sich geändert hat, prüft HIVE Farm nur noch diese Tasche statt jedes Mal alle Plätze, und fällt bei jeder Abweichung automatisch auf eine volle Prüfung zurück. Öffnen, Schrott, Entzaubern, Sul'thraze-Kombination und Händler-Angebot teilen sich denselben Durchgang.
- **Schnellerer Loot, Preise und Händler-Belege:** Fremder Gruppen- und Raid-Loot wird ohne Umweg übersprungen, Item-Preise werden beim selben Drop nicht doppelt abgefragt und manuelle Händler-Verkäufe behalten unveränderte Taschenplätze bei.
- **Autostart bei abgewiesener Instanz:** Ist **HUD → In Instanzen automatisch starten** aktiv und WoW weist den Eintritt nach dem Ladebildschirm ab, fällt eine leere automatisch gestartete Session sauber wieder auf **Bereit** zurück.
- **Einheitliche Sessionwerte:** Der **Neu**-Tooltip im Fenster zeigt jetzt den Netto-Sessionwert (wie das HUD), und geschätzte Sessionwerte tragen das `*` jetzt auch in `/hf status` und beiden **Neu**-Tooltips.

## 1.4.0

### English

HIVE Farm explained itself too much. Window, HUD and tooltips got a good clear-out, and there's a new logo: the HIVE horse now carries a money sack.

- **New look:** The window now matches HIVE Guild Tools and HIVE Combat, with clear headings and red switches. Everything is still in the same four tabs.
- **Way fewer words:** Short names, short tooltips, and no more lines that repeat the label.
- **Calmer HUD:** You see your gold per hour and what the session is worth. The split into safe and estimated gold, and what you've received, is still in the tooltip. Want it back in the HUD? Turn on **HUD → Earnings split**.
- **Start by itself:** Turn on **HUD → Start in instances** and a fresh session starts when you go in. It's off unless you want it, and a session you paused yourself stays paused.
- **Stats:** One switch takes you from your spots to your past sessions.
- **Prices:** Only the price addons you have are in the list. The rest share one line below it. The switch for Demonic Runes is now under **Prices → Item rules**.
- **No more "Near the limit":** The count and the bar already say it. At five instances the tile still shows when the next one is free.
- **Shorter tour:** Pick tile or bar, press Start, done.
- **Please restart WoW once** after this update. A `/reload` isn't enough, because there are new fonts and a new logo.

### Deutsch

HIVE Farm hat zu viel erklärt. Fenster, HUD und Tooltips sind jetzt ordentlich entrümpelt, und es gibt ein neues Logo: Das HIVE-Pferd trägt jetzt einen Geldsack.

- **Neuer Look:** Das Fenster passt jetzt zu HIVE Guild Tools und HIVE Combat, mit klaren Überschriften und roten Schaltern. Alles liegt weiter in denselben vier Reitern.
- **Viel weniger Text:** Kurze Namen, kurze Tooltips und keine Zeilen mehr, die nur den Namen wiederholen.
- **Ruhigeres HUD:** Du siehst dein Gold pro Stunde und den Wert der Session. Was davon sicher, geschätzt und schon erhalten ist, steht weiter im Tooltip. Willst du es wieder im HUD, schalte **HUD → Aufschlüsselung** ein.
- **Startet auch von selbst:** Mit **HUD → In Instanzen automatisch starten** startet eine frische Session, sobald du reingehst. Das ist aus, bis du es einschaltest, und eine Session, die du selbst pausiert hast, bleibt pausiert.
- **Statistik:** Ein Schalter wechselt zwischen deinen Spots und den letzten Sessions.
- **Preise:** In der Liste stehen nur noch die Preis-Addons, die du hast. Der Rest teilt sich eine Zeile darunter. Den Schalter für Dämonische Runen findest du jetzt unter **Preise → Item-Regeln**.
- **Kein „Fast am Limit“ mehr:** Zahl und Balken sagen das schon. Bei fünf Instanzen zeigt die Kachel weiter, wann die nächste frei wird.
- **Kürzere Tour:** Kachel oder Leiste wählen, Start drücken, fertig.
- **Bitte starte WoW nach dem Update einmal neu.** Ein `/reload` reicht nicht, weil neue Schriften und ein neues Logo dabei sind.

## 1.3.0

### English

- **Past sessions.** Press **New** and the finished session joins a list in **Stats → Sessions** with its main spot, time, gold received and gold per hour. The last 30 stay there, and the best rate is named at the bottom. Shift-click a session to share it. The list starts filling with this version.
- **Time left to your gold goal.** The compact HUD and the Session tab now show how long your goal will take at the current rate.
- **Disenchanting from your spellbook counts once.** Before, the item and its materials were both added to your session. Materials from your own older gear no longer count as loot.
- **Zul'Farrak swords stay safe after New.** If combining them pays more, the vendor button no longer sells Jang'thraze and Sang'thraze one by one.
- **What you put on stays on.** If you equip Sul'thraze or a new shield around combining, your old weapon no longer pushes it out.
- **Tidier window.** Prices drops the repeated source order, delete crosses in Stats appear under the mouse, and the Session tab points to the right-click price menu.
- Shared sessions now name the farming spot. In combat, bag changes no longer ask your auction addon for fresh prices.

### Deutsch

- **Letzte Sessions.** Nach einem Klick auf **Neu** steht die fertige Session unter **Statistik → Sessions**, mit Farmspot, Zeit, erhaltenem Gold und Gold pro Stunde. Die letzten 30 bleiben dort, die beste Rate steht unten. Mit Shift-Klick teilst du eine Session. Die Liste füllt sich ab dieser Version.
- **Restzeit bis zum Goldziel.** Die Kachel und der Session-Reiter zeigen jetzt, wie lange du bei deinem Tempo noch brauchst.
- **Entzaubern aus dem Zauberbuch zählt nur einmal.** Bisher landeten das Teil und seine Materialien in der Session. Materialien aus deiner eigenen alten Ausrüstung zählen nicht mehr als Beute.
- **Die Schwerter aus Zul'Farrak sind auch nach Neu sicher.** Lohnt sich das Kombinieren, verkauft der Händlerknopf Jang'thraze und Sang'thraze nicht mehr einzeln.
- **Was du anlegst, bleibt an.** Legst du rund ums Kombinieren Sul'thraze oder einen neuen Schild an, verdrängt ihn deine alte Waffe nicht mehr.
- **Aufgeräumtes Fenster.** Unter Preise steht die Reihenfolge nur noch einmal, die Kreuze zum Löschen erscheinen in der Statistik erst unter der Maus, und der Session-Reiter nennt das Preismenü per Rechtsklick.
- Geteilte Sessions nennen jetzt den Farmspot. Im Kampf fragt das Addon bei Taschenänderungen keine neuen Preise mehr ab.

## 1.2.1

### English

- **Clear ready highlight for Zul'Farrak sword combining.** Once **Jang'thraze** is equipped and its 30-second cooldown finishes, the HUD **Combine** button now stands out in HIVE emerald green with a resting border (and mint text in frameless mode), clearly separated from the warm gold **Equip sword** prompt and the muted amber cooldown state.
- **Automatic weapon re-equip after combining.** HIVE Farm remembers the weapon you wore before equipping **Jang'thraze** (main-hand or off-hand, even across a `/reload` during the cooldown) and puts that exact weapon back on once **Sul'thraze the Lasher** is forged. Combat, locked bags, cursor items, and manually equipped weapons are always respected.
- **Combined Sul'thraze included in vendor loot.** A **Sul'thraze the Lasher** freshly forged in your session is now offered automatically on the vendor sell button (and carried over if you press **New** before selling), while all other epics, older Sul'thraze copies, equipment sets, and custom price rules stay protected.

### Deutsch

- **Klares Ready-Highlight beim Kombinieren der Zul'Farrak-Schwerter.** Sobald **Jang'thraze** angelegt und die 30-Sekunden-Abklingzeit abgelaufen ist, hebt sich der **Kombinieren**-Button im HUD jetzt deutlich in HIVE-Smaragdgrün mit festem Rahmen (und Mint-Text im rahmenlosen Modus) von der goldenen **Schwert anlegen**-Stufe und dem gedimmten Amber-Cooldown ab.
- **Vorige Waffe automatisch wieder anlegen.** HIVE Farm merkt sich die Waffe, die du vor **Jang'thraze** getragen hast (Waffenhand oder Nebenhand, auch über ein `/reload` während des Cooldowns hinweg), und zieht genau diese Waffe direkt nach dem Schmieden von **Sul'thraze der Peitscher** wieder an. Kampf, gesperrte Taschenplätze, belegter Cursor und manuell angelegte Waffen werden dabei sauber respektiert.
- **Kombiniertes Sul'thraze landet im Vendor-Verkauf.** Ein frisch in der Session geschmiedetes **Sul'thraze der Peitscher** wird jetzt automatisch im Händler-Verkaufsbutton angeboten (und bleibt auch bei **Neu** vor dem Händlerbesuch erhalten), während alle anderen Epics, ältere Sul'thraze-Kopien, Ausrüstungssets und eigene Preisregeln geschützt bleiben.

## 1.2.0

### English

- **Right-click per-item pricing (Market, Vendor, Custom & 0g Ignore).** Right-click any drop in the **Session** loot list or the compact HUD drop list to open the new HIVE pricing menu instead of deleting the row on accident. Pick **Automatic**, **Market value (AH)**, **Vendor price**, or enter a **Custom price** right inside the menu (`2g 50s`, `1.5`, `50s`, `75c`, or hit the **0g** button to ignore clams and containers you open instead of selling).
- **Safe separation between valuation and vendor sales.** Setting an item to **Vendor price** updates your gold per hour and keeps it out of automatic vendor sales and disenchanting. Flip **Also offer at merchant** inside the same menu (or Shift-click a row) only when you actually want the vendor button to sell that item for you. Market and custom rules protect items at the merchant and from low-bag junk deletion too.
- **Item price rules manager & `/hf price`.** Open **Prices → Item rules** to review, edit, or clear every saved rule in one place, drag any item straight from your bags onto the drop bar before your first pull, or set rules in chat with `/hf price [Item] auto | ah | vendor | sell | 2g50s | 0`. Updating from 1.1.4 or earlier? Restart WoW once so the client loads the new file (`ItemRules.lua`).

### Deutsch

- **Preisregeln pro Item per Rechtsklick (Marktwert, Händler, Eigener Preis & 0g).** Ein Rechtsklick auf Beute in der **Session**-Liste oder im kompakten HUD öffnet jetzt das neue HIVE-Preismenü, statt die Zeile versehentlich zu löschen. Wähl dort direkt **Automatisch**, **Marktwert (AH)**, **Händlerpreis** oder trag einen **Eigenen Preis** ein (`2g 50s`, `1,5`, `50s`, `75c` oder per 1-Klick-Knopf **0g** für Muscheln und Behälter, die du öffnest statt verkaufst).
- **Klare Trennung zwischen Bewertung und Händlerverkauf.** Mit **Händlerpreis** zählt ein Item konservativ zum Händlerwert, bleibt beim Händler und Entzaubern aber geschützt. Erst wenn du zusätzlich **Auch beim Händler anbieten** einschaltest (oder Shift-Klick nutzt), bietet der Händler-Knopf das Item automatisch zum Verkauf an. Markt- und eigene Regeln schützen das Item genauso beim Händler und vor dem Plunder-Löschen.
- **Item-Regeln verwalten & `/hf price`.** Unter **Preise → Item-Regeln** siehst, änderst oder löschst du alle gespeicherten Regeln an einem Ort, ziehst Items direkt aus der Tasche in die Leiste (schon vor dem ersten Pull) oder setzt Regeln im Chat mit `/hf price [Item] auto | ah | vendor | sell | 2g50s | 0`. Update von 1.1.4 oder älter? Starte WoW einmal neu, damit der Client die neue Datei (`ItemRules.lua`) lädt.

## 1.1.4

### English

- **AuctionDB (AHDB) price source.** HIVE Farm now reads WoW Forever’s AuctionDB directly for auction estimates, disenchanting materials and exact random-suffix gear, and refreshes automatically after scans or shared updates. Drag **AuctionDB (AHDB)** into your preferred spot under **Prices**.
- **TSM `AHDBMinBuyout` option.** If you use TradeSkillMaster, you can now pick `AHDBMinBuyout` right in the TSM price picker. Hover any TSM option to see the exact string and how it behaves. If `AHDBMinBuyout` isn’t registered in TSM, HIVE Farm notes that in **Prices** and moves on to the next source in your list instead of falling back to `DBMarket`.
- **Even spacing on the compact HUD breakdown.** The small labels under gold per hour (`Gold` / `Vendor` and `Session`) now use the heavier Inter face on the pixel grid, fixing false gaps before letters like `d` in WoW’s text renderer.

### Deutsch

- **AuctionDB (AHDB) als direkte Preisquelle.** HIVE Farm liest jetzt direkt aus AuctionDB für WoW Forever — für Auktionsschätzungen, Entzauberungsmaterial und Ausrüstung mit Zufallsboni — und aktualisiert sich nach Scans oder geteilten Updates von selbst. Zieh **AuctionDB (AHDB)** unter **Preise** einfach an deine Wunschposition.
- **TSM-Option `AHDBMinBuyout`.** Wenn du TradeSkillMaster nutzt, kannst du jetzt auch `AHDBMinBuyout` direkt im TSM-Auswahlfeld wählen. Im Tooltip siehst du jeweils den genauen String und wie er arbeitet. Ist `AHDBMinBuyout` in TSM nicht aktiv, zeigt **Preise** das an und HIVE Farm prüft statt `DBMarket` direkt die nächste Quelle deiner Liste.
- **Sauberere Abstände im Kompakt-HUD.** Die kleinen Beschriftungen unter Gold pro Stunde (`Gold` / `Händler` und `Session`) nutzen jetzt die kräftigere Inter-Schrift am Pixelraster, sodass in WoW keine scheinbaren Lücken mehr vor Buchstaben wie `d` entstehen.

## 1.1.3

### English

- **Received** shows looted coins and confirmed vendor sales of this session’s drops, before expenses. Hover over the gold figure or type `/hf gold` for the breakdown down to the last copper. Older items and auction estimates stay out.
- If you sell and repair at the same time, the sale and the repair bill show up separately. A sale already in progress can still count just after you close the vendor window.
- The Start prompt and “No drops yet” are a little larger and easier to read. Hints in the menu, tour and vendor window use the same heavier type.
- Set a gold goal with `/hf goal 150` or click the gold figure on the micro bar. Type `/hf goal` to check it and `/hf goal 0` to turn it off.
- Hover over a dungeon in Stats to see the last three to five loot values behind the median, newest first.
- If you enter a dungeon before pressing Start, the HUD tells you the timer is running and loot tracking is still off. The tour and price settings now explain what the asterisk covers.
- The ZF button shows Sul’thraze even while WoW is loading the sword icon.
- Wait for Jang’thraze’s cooldown to end before clicking. Holding the button down during the countdown won’t combine the swords. If your weapon or the offer changes, click again to confirm. While the pair is loading, both swords stay out of the vendor and disenchant queues.
- The junk button now skips enchanted grey gear and pieces in saved sets.
- The run timer resumes after you log back in as a ghost. Going straight from one instance to another no longer skews your best time. You can pause at the exit and still get credit for that run. Starting a new session mid-run leaves the run in the old one.
- Your first drop after AFK and late rolls go to the right run. If your preferred source has fresh prices for all the materials, HIVE Farm uses those prices for disenchanting. An old scan for a random enchantment no longer hides a newer estimate from a source higher on your list.

### Deutsch

- Unter **Erhalten** siehst du, wie viel Gold du geplündert und für die Beute dieser Session beim Händler bekommen hast. Fahr über den Goldbetrag oder gib `/hf gold` ein. Die Beträge stehen dort bis aufs Kupfer, vor Abzug der Ausgaben. Altbestand und AH-Schätzungen zählen dabei nicht mit.
- Verkaufst und reparierst du gleichzeitig, siehst du Erlös und Reparaturkosten getrennt. Auch wenn du das Händlerfenster gleich schließt, kann eine ausstehende Bestätigung noch zählen.
- Der Start-Hinweis und „Noch keine Drops“ sind etwas größer und heller. Auch im Menü, in der Tour und beim Händler sind die Hinweise jetzt kräftiger gesetzt.
- Mit `/hf goal 150` setzt du dir 150 Gold als Ziel. In der Micro-Leiste geht das auch per Klick auf den Goldbetrag. `/hf goal` zeigt dein Ziel an, `/hf goal 0` schaltet es aus.
- Fahr in der Statistik mit der Maus über einen Dungeon. Unter dem Median siehst du die letzten drei bis fünf Beutewerte, den neuesten zuerst.
- Bist du schon im Dungeon, bevor du auf Start klickst? Das HUD zeigt dir jetzt, dass die Uhr läuft und die Beute noch nicht zählt. Die Tour und die Preiseinstellungen erklären den Stern bei Schätzwerten.
- Der ZF-Knopf zeigt auch dann Sul’thraze, wenn WoW das Schwertsymbol noch lädt.
- Warte mit dem Klick, bis Jang’thraze bereit ist. Hältst du den Knopf schon während der Abklingzeit gedrückt, bleiben die Schwerter beim Loslassen getrennt. Nach einem Waffenwechsel oder einem neuen Angebot musst du erneut klicken. Solange die Daten für das Paar laden, bietet HIVE Farm beide Schwerter weder zum Verkauf noch zum Entzaubern an.
- Beim Löschen von Plunder bleiben verzauberte graue Ausrüstung und Teile aus gespeicherten Sets in der Tasche.
- Nach dem Ausloggen als Geist läuft die Uhr beim Wiedereinstieg wieder mit. Ein direkter Wechsel zwischen zwei Instanzen verfälscht die Bestzeit nicht mehr. Drückst du am Ausgang auf Pause, zählt der Run trotzdem. Beginnst du mittendrin eine neue Session, bleibt der Run bei der alten.
- Die erste Beute nach AFK und späte Würfelgewinne landen im richtigen Run. Hat deine bevorzugte Quelle aktuelle Preise für alle Materialien, gelten sie fürs Entzaubern. Bei Zufallsboni kann ein alter Scan die aktuelle Schätzung weiter oben in deiner Liste nicht mehr verdecken.

## 1.1.2

### English

- **Track and guide combining Sul’thraze the Lasher in Zul’Farrak.** Once you loot both **Sang’thraze the Deflector** and **Jang’thraze the Protector** in your session, HIVE Farm now offers a guided HUD action (when combining pays more than vendor or disenchanting and your character can equip swords): first click equips **Jang’thraze**, then the button shows the 30-second equip cooldown countdown, and a second click combines both swords into **Sul’thraze the Lasher**.
- **Accurate session & run totals plus vendor safety.** Forging **Sul’thraze the Lasher** automatically removes the two rare swords and credits the epic sword at its higher vendor value — both mid-run in Zul’Farrak and while paused in town, without pulling pre-existing gear into your gold per hour. While the combine prompt is active (and not skipped), the merchant button also holds the two swords back so you don’t sell them individually by mistake.

### Deutsch

- **Sul’thraze der Peitscher direkt im HUD anbieten und richtig anrechnen.** Sobald du in Zul’Farrak **Sang’thraze der Schmetterer** und **Jang’thraze der Beschützer** in deiner Session gelootet hast, bietet HIVE Farm (sofern Kombinieren mehr Gold bringt und dein Charakter Schwerter anlegen kann) eine geführte HUD-Aktion an: erster Klick legt **Jang’thraze** an, danach zählt der Button den 30-Sekunden-Ausrüst-Cooldown runter, und der zweite Klick kombiniert beide Schwerter zu **Sul’thraze der Peitscher**.
- **Exakter Session- & Run-Wert plus Händler-Schutz.** Beim Schmieden nimmt HIVE Farm die beiden blauen Einzelschwerter automatisch aus der Session raus und rechnet stattdessen das epische Schwert mit seinem höheren Händlerwert an — direkt im Run genauso wie pausiert in der Stadt, ohne Altbestand aus den Taschen einzuschleusen. Solange der Kombinieren-Hinweis aktiv (und nicht übersprungen) ist, hält der Händler-Knopf die beiden Schwerter zurück, damit sie nicht aus Versehen einzeln verkauft werden.

## 1.1.1

### English

- **Reset on your alt at 4/5 without a warning.** If your farm character logged out in the dungeon, their re-login takes the fifth entry, so by HIVE Farm’s count a reset at 4/5 is safe. HIVE Farm now only warns at **5/5**, when your farm character would really be sent to their hearthstone location.

### Deutsch

- **Bei 4/5 ohne Warnung auf dem Alt zurücksetzen.** Ist dein Farmchar im Dungeon ausgeloggt, bekommt er beim Einloggen den fünften Eintritt. Nach HIVE Farms Zählung ist ein Reset bei 4/5 also sicher. HIVE Farm warnt jetzt erst bei **5/5**, wenn dein Farmchar wirklich am Ruhesteinort landen würde.

## 1.1.0

### English

- **Count Demonic Runes at Dark Rune value (optional).** Under **Prices → Valuation & filter**, turn on **Demonic Runes as Dark Runes** (off by default) to value soulbound Demonic Runes at the current Dark Rune auction price from your active price sources. Because you save yourself buying Dark Runes, the full buy price counts without the 5% seller cut.
- **Always tracked when enabled.** While the option is on, Demonic Runes still count even if your minimum stats quality is set to **Uncommon+** or **Rare+**. Toggling the switch immediately recalculates Demonic Runes already tracked in your session.
- **Clear breakdown on hover.** Whenever a session includes valued Demonic Runes, hovering your session gold or gold per hour in the HUD, Session tab or window status pill shows how many runes and how much value come from them, and the loot tooltip names the Dark Rune source directly.

### Deutsch

- **Dämonische Runen optional wie Dunkle Runen bewerten.** Unter **Preise → Bewertung & Filter** gibt es neu den Schalter **Dämonische wie Dunkle Runen** (standardmäßig aus). Ist er an, zählt HIVE Farm für seelengebundene Dämonische Runen den aktuellen AH-Preis der Dunklen Rune aus deiner Preisquellen-Kaskade — zum vollen Kaufpreis ohne 5 % Verkaufsgebühr, weil du dir den Kauf sparst.
- **Immer mitgezählt, wenn aktiv.** Solange der Schalter an ist, zählen Dämonische Runen auch dann mit, wenn die Mindestqualität für die Statistik auf **Grün+** oder **Blau+** steht. Beim Umschalten werden bereits erfasste Dämonische Runen in einer laufenden Session sofort neu berechnet.
- **Klarer Hinweis im Mouseover.** Stecken bewertete Dämonische Runen in der Session, zeigt der Tooltip am erwirtschafteten Gold (HUD, Session-KPIs und Fenster-Statusleiste) direkt an, wie viel davon aus Dämonischen Runen stammt; im Beute-Tooltip steht zudem direkt die Dunkle Rune als Preisquelle.

## 1.0.0

### English

- **Compare dungeon runs.** Check your time and loot as you leave. Open **Stats** from the gear to see a typical run for each dungeon, based on the median of your last three to five complete runs. Hover for the range and the share from coins and vendor loot.
- **Check the limit before a reset.** HIVE Farm counts each visit until an hour after you leave or log out inside. At **4/5**, you’ll see **Near the limit**; at **5/5**, the HUD shows the estimated countdown until the next free slot. If you logged out in a dungeon with your group, your reset alt gets a warning too. Shift-click **Reset** to proceed. If WoW turns you away, **Entry denied** stays visible even when a local timer ends.
- **Choose one profit margin.** Under **Prices**, set the minimum gain for auctions and disenchanting. New installs start at 5%. Updates keep your previous disenchant margin. With the 5% auction cut enabled, the comparison uses both item and material prices after fees.
- **Check the next sale.** Hover over **Sell vendor loot** before each click. Sell up to 12 stacks at a time, including eligible loot in the reagent bag. Grey items go first, including those you already had. More expensive gear goes last to keep it in buyback longer. HIVE Farm checks prices and items again when you click. If an older session lost track of a soulbound drop, **Review soulbound gear** lets you pick individual pieces. Check each one carefully. Older gear can look identical.
- **Keep valuable drops.** Low demand can lower your gold estimate. Selling and disenchanting still use the full auction value after fees. Left-click changes the estimate for this session. Shift-click sets a permanent sale rule for the exact variant. Without an auction price, pick tradeable white and green gear individually under **Review unpriced loot**. Your choice lasts for one vendor visit.
- **Follow your loot.** Confirmed sales keep their vendor value. The HUD still offers to open fresh clams hidden by the stats filter. In town, open containers or disenchant gear from the HUD. Coins, loot and materials count toward the original farm while the timer stays paused. Your repair costs still count in town. Late roll wins go to the right run.
- **Less work while looting.** Looting 10 items at once takes 96% fewer bag slot checks than in 0.9.7. HIVE Farm still checks each item when you click to sell or disenchant.
- **Try the new HUD.** Click the arrows by the gear to switch layouts. Look for sharper text, new portraits for The Barrow Deeps and Hyjal Summit, and clearer totals for estimated loot, costs and pending prices. Shift-click a recent run to share it.

Use **New** to clear the session or **Reset** to reset a dungeon. `/hf new` and `/hf reset` now lead to the confirmation or button. Restart WoW once after updating from 0.9.x to load the new fonts and textures. Your settings and history carry over.

### Deutsch

- **Runs vergleichen.** Beim Verlassen siehst du Zeit und Beute. Unter **Zahnrad → Statistik** steht der typische Ertrag pro Instanz. Dafür zählt der Median deiner letzten drei bis fünf vollständigen Runs. Der Tooltip zeigt die Spanne und den sicheren Anteil.
- **Limit vor dem Reset prüfen.** HIVE Farm zählt jeden Besuch bis eine Stunde nach dem Verlassen oder Ausloggen in der Instanz. Bei **4/5** steht **Fast am Limit**; bei **5/5** zeigt das HUD die geschätzte Restzeit bis zum nächsten freien Platz. Loggst du in der Gruppe im Dungeon aus, warnt dich HIVE Farm dann auch auf dem Reset-Alt. Mit Umschalt-Klick kannst du trotzdem zurücksetzen. Hat WoW dich abgewiesen, bleibt **Eintritt abgelehnt** auch nach Ablauf eines lokalen Timers stehen.
- **Eine Marge für AH und Entzaubern.** Unter **Preise** gilt ein gemeinsamer Mindestgewinn. Neuinstallationen starten mit 5 %. Beim Update bleibt deine bisherige Entzauber-Marge erhalten. Ist die AH-Gebühr aktiv, zählen der Auktionspreis und der geschätzte Materialwert jeweils abzüglich 5 %.
- **Beim Händler nachsehen.** Fahr vor jedem Klick über **Händlerloot verkaufen**. Pro Klick gehen bis zu zwölf Stapel raus, auch passende Beute aus dem Reagenzienbeutel. Graues geht zuerst weg, auch aus dem Altbestand. Teurere Ausrüstung kommt zum Schluss und bleibt so länger im Rückkauf. HIVE Farm prüft Preise und Gegenstände beim Klick erneut. Fehlt bei einer älteren Session die Zuordnung, kannst du über **Gebundene Beute prüfen** einzelne Stücke auswählen. Schau genau hin. Alte Ausrüstung kann genauso aussehen.
- **Wertvolle Drops behalten.** Eine geringe Nachfrage kann die Goldschätzung drücken. Beim Verkauf und Entzaubern zählt trotzdem der volle AH-Erlös nach Gebühren. Ein Linksklick ändert die Schätzung für diese Session. Shift-Klick merkt sich die genaue Variante dauerhaft für den Händler. Unter **Beute ohne AH-Preis prüfen** wählst du handelbare weiße und grüne Ausrüstung ohne bekannten Kurs einzeln aus. Die Auswahl gilt für diesen Händlerbesuch.
- **Beute wiederfinden.** Für bestätigte Verkäufe zählt der Händlererlös. Frische Muscheln lassen sich auch öffnen, wenn der Statistikfilter sie ausblendet. Öffnest du in der Stadt Behälter oder entzauberst du über das HUD, zählen Münzen, Gegenstände und Materialien für den ursprünglichen Farmspot. Die Uhr bleibt stehen, deine Reparaturkosten zählen weiter. Später gewonnene Würfe landen im richtigen Run.
- **Weniger Taschenabfragen.** Beim Plündern von zehn Gegenständen auf einmal sind 96 % weniger Abfragen einzelner Taschenplätze nötig als in 0.9.7. Beim Klick auf Verkaufen oder Entzaubern prüft HIVE Farm den Gegenstand weiterhin direkt.
- **HUD ausprobieren.** Die Pfeile neben dem Zahnrad wechseln die Ansicht. Schrift und Logo sind schärfer, Barrow Deeps und Hyjal haben eigene Porträts. Schätzungen, Kosten und offene Preise sind leichter zu erkennen. Mit Umschalt-Klick auf einen Run teilst du das Ergebnis.

Mit **Neu** leerst du die Session, mit **Reset** setzt du die Instanz zurück. `/hf new` und `/hf reset` führen zur Rückfrage oder zum Knopf. Starte WoW nach dem Update von 0.9.x einmal neu, damit die neuen Schriften und Texturen geladen werden. Einstellungen und Verlauf bleiben erhalten.

## 0.9.7

- **Goldwright & auxForever price support:** Added **Goldwright** (`GoldwrightAPI` v3 with live `READY`/`PRICES_CHANGED` refresh and native disenchant values) as a built-in price source in the **Prices** tab, and updated **aux** support to read **auxForever**'s official `AuxForeverAPI` (including price age checks, while keeping legacy `aux-addon` as fallback).
- **Disenchant values without TSM or Auctionator (and honest BoP pricing for non-enchanters):** Enchanters running **NaowhForever**, **Goldwright**, **auxForever** or **Auctioneer** alone now get the 1-click Disenchant button too, backed by a built-in WoW Forever (`1.60.1`) disenchant material table evaluated against your active price source. BoP disenchant pricing now applies strictly to Enchanters, so non-enchanters see true vendor value for soulbound drops instead of unreachable disenchant estimates.
- **Recent runs history & voluntary one-click share:** Toggle the **Runs** panel in the **Session** tab between **Best** and **Recent** to review your last 20 dungeon runs with duration, personal-best pace and gold earned. Click **Share** (or click any recent run / run `/hf share`) to post a clean one-liner to your party, raid or guild when you want to — never automatically and never to `/say` or `/trade` unasked.

## 0.9.6

- **Reliable Valuable Drop alerts even outside an active session:** Looting a valuable drop (such as a rare or epic BoE recipe) now triggers the Highlight Drop toast whenever **Highlight drops from** is enabled — even if your GPH session is still in **Ready** or paused — without starting or altering your session numbers. Pushed items and non-farm windows (AH, mail, merchant, trade, bank) stay safely filtered out.
- **NaowhForever price source & TSM Market fallback:** Added **NaowhForever** (`NaowhForever.AuctionPrice`) as a built-in price source in the **Prices** tab (with live cache refresh on scan updates and when closing the Auction House), and added an automatic `DBMarket` fallback when TSM's default `DBMinBuyout` has no current listing for rare items.
- **Hardened Forever 16001 loot parsing, async item loading & toast queue:** Added support for bonus-roll loot lines, bare `|Hitem:` links and plain `[Name]` loot lines, hooked `GET_ITEM_INFO_RECEIVED` alongside `ITEM_DATA_LOAD_RESULT` (with numeric `itemID` fallback) so first-time uncached drops never miss their toast, and hardened the toast queue against interrupted animations (`OnStop` / `OnHide` / timeout recovery).

## 0.9.5

- **Reset button always stays visible after leaving a dungeon:** Stepping outside after a long run (> 60 min, once the hourly lockout slot has expired) or a quick no-combat/fast-loot run now keeps the instance bar and **Reset** button visible until you reset the instance. Added live zone reconciliation (`ZONE_CHANGED`, 1s post-portal check and active ticker sync) plus `LOOT_READY` / `CHAT_MSG_MONEY` activity detection so portal timing or fast-loot addons can never leave the Reset state stuck.
- **Clearer, centered Valuable Drop alert:** Enlarged and vertically centered the item name alongside the icon in the big-drop toast so drops like **Destiny** stand out clearly at a glance.

## 0.9.4

- **Reliable, easy-to-hit disenchant skip button:** Hovering the **×** on the disenchant bar now stays cleanly highlighted while the session timer ticks, spans the full row height with a wider click area and clear HIVE-red hover frame, and leaves a neat gap below the tooltip.
- **Sharper icons at every UI scale:** Rebuilt the icon set so thin lines stay crisp and bright instead of looking dark or smudged when scaled down, and sized the disenchant **×** up to match the rest of the HUD.

## 0.9.3

- **Minimum profit for disenchanting (10% default):** HIVE Farm no longer asks you to disenchant items over tiny gains like a few copper. By default, disenchanting only shows up when the expected value beats vendor or auction prices by at least **10%**, and you can change that threshold anytime in the **Prices** tab (**0% / 5% / 10% / 20% / 30%**). BoP drops and slow-selling BoEs below the margin fall back to vendor pricing (items with outdated auction scans stay safely protected from automatic selling).
- **Skip button on disenchant:** Added an **×** button right on the disenchant bar in the Compact HUD, Micro Bar, Frameless HUD and Session window. One click removes the item from this session's disenchant list while keeping it safe in your bags (right-click still works too).
- **Pause and New usable during combat:** While **Click-through in combat** keeps the rest of the HUD out of your way, you can now click **Start / Pause** and **New → Sure?** right in the middle of a fight.

## 0.9.2

- **Steady HUD when clearing a session:** The HUD now anchors from its top edge (`TOPRIGHT` / `TOPLEFT`, migrating existing positions in place without moving them) and keeps the optional short drop list at a consistent height with a calm empty state instead of collapsing it away. Clicking **New → Sure?** simply clears your numbers back to zero while the window stays right where it is under your cursor, and the button tooltip updates right away.

## 0.9.1

- **Run timer row never clips or jitters:** Removed the fixed narrow width on the HUD run timer so durations like `04:48` or `01:04:48` are never truncated to `04:...` at any UI scale. Zone names, personal best times, deltas and the micro bar's low-bag badge now anchor to live-measured digit slots so the row stays completely steady as digits tick.

## 0.9.0

First public release of **HIVE Farm** for World of Warcraft: Forever (1.60.1).

- **Honest gold per hour:** Tracks only what drops after you press Start, with a calm 60-second ramp so early spikes do not skew your rate. Uses prices from TSM, Auctionator, Auctioneer or aux (or vendor prices alone), never values items below vendor, and subtracts the 5% auction cut, repair costs and optional consumables. Sessions keep running across `/reload`, disconnects and quick alt swaps.
- **Lockouts and run times:** Account-wide 5 instances per hour tracker with the next open slot countdown, per-dungeon run timer with personal bests, one-click reset button, and automatic group reset sync when your leader also runs HIVE Farm.
- **One-click disenchant and vendor sell:** Enchanters get a combat-safe HUD button whenever disenchanting session loot pays more than vendor or AH. At merchants, farmed vendor loot sells in safe 12-slot batches even after the session ends. Your own gear and epics are never touched.
- **Spot comparison:** Compare your dungeons and open-world zones side by side in the Stats tab, split into gold already in your bags and estimated AH or disenchant value.
- **Flexible HUD:** Switch anytime between the Compact HUD, Slim Micro Bar or box-free Frameless mode, with optional Gold Goal progress, 20g+ big-drop alerts, AFK and city auto-pause, a one-page quick tour, and full English and German (`deDE`) support.

## 0.1.0 (2026-12-08)

- Initial internal guild build for WoW Forever (`16001`).
