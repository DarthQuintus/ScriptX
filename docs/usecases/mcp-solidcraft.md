# Anwendungsfall: Sortierkasten nach Maß mit SolidCraft

Du brauchst einen Einsatz für eine Schublade, jedes Mal in anderer Größe. Statt ihn im CAD-Programm neu zu zeichnen, gibst du
in ScriptX vier Zahlen ein. Das Script lässt SolidCraft den Kasten bauen und legt zwei Dateien ab:
die STL für den Drucker und das SolidCraft-Modell zum Weiterbearbeiten.

![Sortierkasten 120 × 80 × 40 mm mit drei Fächern](sortierkasten.png)

Eine KI ist nicht beteiligt: Das Script ruft die Werkzeuge von SolidCraft über `MCPClient` direkt auf. Gleiche Maße ergeben den gleichen Kasten.

## Einrichten

1. Ausgabeordner anlegen. SolidCraft schreibt nur in Ordner, die du ihm im Befehl erlaubst.

   ```bash
   mkdir -p ~/SolidCraft-Export
   ```

2. In ScriptX unter **Einstellungen › KI › MCP-Server für Scripts** auf **Server hinzufügen …** klicken. `NAME` ist dein Benutzername;
   `~` und `$HOME` gehen hier nicht.

   | Feld | Eintrag |
   |---|---|
   | Name | `solidcraft` |
   | Befehl | `/Applications/SolidCraft.app/Contents/MacOS/solidcraft-cli mcp --headless --allow-path /Users/NAME/SolidCraft-Export` |
   | Umgebungsvariablen | keine |

   Nach dem Sichern prüft ScriptX den Server und zeigt „Bereit“ mit der Zahl der Werkzeuge.

3. [Sortierkasten.js](Sortierkasten.js) in deinen Scripts-Ordner kopieren. Liegt dein Ausgabeordner woanders, passe oben `FOLDER` an.

`--headless` lässt SolidCraft unsichtbar in einer eigenen Sitzung arbeiten. Ein Entwurf, den du gerade in der App offen hast, bleibt unberührt.

## Benutzen

Script starten, Maße eingeben, **Bauen**. Beim ersten Mal fragt ScriptX, ob das Script `solidcraft` nutzen darf. Danach erscheint das Bild,
in der Konsole stehen Fachbreite, Gewicht und die beiden Dateien. Das Gewicht gilt für massiven Druck in PLA.

Ohne Dialog geht es über eine Adresse, etwa aus einem Kurzbefehl:

```
scriptx:///run/Sortierkasten?l=120&b=80&h=40&n=3
```

## So arbeitet das Script

| Schritt | Werkzeug | Was passiert |
|---|---|---|
| Bauen | `batch` | Block, runde Kanten, Aushöhlen und Trennwände in einem Aufruf. Scheitert ein Schritt, nimmt SolidCraft alle zurück. |
| Prüfen | `expect` in `batch` | Das Script rechnet das Volumen selbst aus. Weicht das Modell ab, endet der Aufruf mit `tool_error`, und es entsteht keine Datei. |
| Sichern | `call_command` | `file.export_stl` und `file.save_as` schreiben in den erlaubten Ordner. |
| Zeigen | `screenshot` | Das Bild kommt als `Image` in `r.images` zurück. |

## Für eigene Scripts

- Welche Werkzeuge ein Server hat, zeigt `console.log(await new MCPClient("solidcraft").listTools())`. SolidCraft nennt dort nur die wichtigsten;
  `screenshot` fehlt in der Liste und lässt sich trotzdem aufrufen. Mit `--all-tools` im Befehl erscheinen alle.
- Befehle für `batch` und `call_command` findest du mit `callTool("find_commands", { query: "hole" })`.
- Eine Änderung am Befehl, etwa ein anderer Ordner, löst die Rückfrage von ScriptX neu aus.

Alles Weitere zu `MCPClient` steht in der [Anleitung, Abschnitt 4](../scripting.de.md#4-werkzeuge-anderer-mcp-server-nutzen).
