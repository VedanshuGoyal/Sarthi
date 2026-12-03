# Bundled type

Both apps are set in **Anek** (Ek Type, SIL Open Font License 1.1 — `OFL.txt`):
Anek Latin for English, Anek Devanagari for Hindi. One family, drawn for both
scripts, shipped in the app — nothing is fetched at run time.

| File | Source | Changes |
|---|---|---|
| `AnekLatin.ttf` | google/fonts `ofl/aneklatin/AnekLatin[wdth,wght].ttf` | width pinned at 100; weight axis kept (100–800); `unitsPerEm` 2000 → 1786 so a given font size draws 12% larger (Anek's letters are small on the em) |
| `AnekDevanagari.ttf` | google/fonts `ofl/anekdevanagari/AnekDevanagari[wdth,wght].ttf` | width pinned at 100; weight axis kept |

Rebuild (needs `fonttools`):

```sh
fonttools varLib.instancer 'AnekLatin[wdth,wght].ttf' wdth=100 -o AnekLatin.ttf
fonttools varLib.instancer 'AnekDevanagari[wdth,wght].ttf' wdth=100 -o AnekDevanagari.ttf
python3 -c "from fontTools.ttLib import TTFont; f=TTFont('AnekLatin.ttf'); f['head'].unitsPerEm=1786; f.save('AnekLatin.ttf')"
```

`FontWeight` drives the weight axis, so `w400`–`w800` all come from the one file.
