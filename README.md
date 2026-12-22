<img src="docs/icon.png" width="96" alt="Icona di Foglio">

# Foglio

Memo e liste di attività sempre a portata di mano, per macOS 15 e successivi (Apple Silicon).

- Finestre leggere, ridimensionabili, anche sempre in primo piano
- Testo formattato, elenchi e checklist con attività completate da nascondere, rimuovere e ripristinare
- Salvataggio automatico in locale: nessun account, nessun servizio esterno
- Libreria, elenco nella barra dei menu, scorciatoie globali, widget, tema chiaro e scuro

## Installare

Non c'è ancora una versione già pronta da scaricare: l'app si compila dal codice.

    scripts/build.sh
    ditto dist/Foglio.app /Applications/Foglio.app

Per aggiornare, esci da Foglio e ripeti i due comandi. I memo non vengono toccati.

## Compilare

    scripts/build.sh      # crea dist/Foglio.app, widget compreso
    scripts/test.sh       # 40 test: modello, salvataggio, editor, finestre

Bastano i Command Line Tools con un SDK macOS 26; Xcode non è necessario. Per firmare con un certificato:
`SIGN_IDENTITY="Developer ID Application: …" scripts/build.sh`. Per provare senza toccare i propri memo:
`open --env FOGLIO_HOME=/percorso/di/prova dist/Foglio.app`.

## Architettura

| Modulo | Contenuto |
|---|---|
| `FoglioCore` | Memo a blocchi, operazioni pure sulle liste, Markdown, salvataggio. Nessuna UI |
| `FoglioKit` | Store, editor (AppKit), finestre (AppKit), viste (SwiftUI), menu e scorciatoie |
| `Foglio` | Punto d'ingresso |
| `FoglioWidget` | Estensione WidgetKit, in sola lettura |

- **Finestre e testo in AppKit, controlli in SwiftUI.** Livello, spazi e trascinamento richiedono `NSWindow`;
  caselle interattive, barratura animata e righe comprimibili richiedono `NSTextView` con TextKit 1.
- **Il significato è separato dall'aspetto.** L'editor conserva tipo di blocco e stile; font e colori si ricavano
  in `EditorTheme`. Per aggiungere uno stile si parte da `InlineStyle`.
- **Nascondere non modifica il testo.** Le attività completate vengono compresse a zero nel layout.
  "Rimuovi" le sposta nell'archivio del memo, da cui si ripristinano.

## Dati

`~/Library/Application Support/Foglio/Memos`, un file JSON per memo, scritto in modo atomico entro circa mezzo secondo.
I file illeggibili finiscono in `Danneggiati`, mai cancellati. Il cestino conserva i memo per 30 giorni.

## Limiti di macOS

- **Un widget non può contenere un editor** né stare sopra le altre finestre: per scrivere servono le finestre dei memo.
- **Il widget passa dall'app per spuntare un'attività** (link `foglio://`). I pulsanti che agiscono senza aprirla
  richiedono i metadati App Intents, generati solo da Xcode. Per lo stesso motivo il memo da mostrare si sceglie
  nell'app, con "Mostra nel widget".
- **Senza certificato Apple** la firma è locale: l'app funziona su questo Mac, per distribuirla serve la notarizzazione.
- **SDK 27 senza Xcode**: SwiftUI usa macro assenti dai Command Line Tools, quindi `scripts/env.sh` sceglie l'SDK 26.

## Scorciatoie

| | |
|---|---|
| ⌃⌥N, ⌃⌥M | Nuovo memo, elenco (da qualsiasi app) |
| ⌘N, ⌘0, ⌃⇥ | Nuovo memo, libreria, memo successivo |
| ⇧⌘L, ⇧⌘U | Checklist, segna come completata |
| ⇧⌘J, ⇧⌘K | Nascondi o rimuovi le completate |
| ⌥⌘1, ⌥⌘2, ⌥⌘0 | Titolo, intestazione, testo |
| ⌥⌘3, ⌥⌘4 | Elenco puntato, numerato |
| ⌘B ⌘I ⌘U, ⇧⌘E, ⌘+ ⌘- | Stili, evidenzia, dimensione |
| ⇥ ⇧⇥, ⌃⌘↑ ⌃⌘↓ | Rientro, sposta riga |
| ⌥⌘P, ⌥⌘M, ⌘1…⌘8 | Primo piano, riduci a barra, colore |

A inizio riga: `[] ` attività, `- ` elenco, `1. ` numeri, `# ` titolo, `## ` intestazione.

## Licenza

[MIT](LICENSE)
