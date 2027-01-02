# Text languages

Put a pack at mods/Spanish/content.json and restart. Rename the folder off-Spanish to disable it. Use one language at a time. Active folders load alphabetically, with later entries winning. Voices are independent. Original files and saves stay unchanged.

## Making a pack

Run these commands from the project root with Python 3 after installation finishes.

    python tools/language_pack.py export data catalogue.json
    python tools/language_pack.py build data mods/Spanish/content.json catalogue.json

Between commands, edit only the final string in each row of the UTF-8 catalogue. Leave it empty for original wording. Rows may be omitted. For example, this entire catalogue changes two prompts.

    [
      ["scripts/windows.json", ["0"], "You sure?", "¿Seguro?"],
      ["scripts/windows.json", ["1"], "Yes", "Sí"]
    ]

Keep insertion codes, formatting tokens, button symbols and intentional line breaks. Text length affects dialogue cues and layout. Check each screen in game. The tool refuses existing outputs. Build to a fresh path for revisions. Distribute just the generated content.json for text you have permission to share.

## Import from a second extraction

    python tools/language_pack.py compare data mods/Spanish/content.json translated-data

Both trees must already be extracted in the same format with matching entries. This compares by file and position. Check the results, especially custom character mappings and reordered pages. A console xdelta file is a binary patch and cannot be dropped directly into mods. This tool does not apply disc patches or decode a custom font.

Coverage includes exported dialogue pages, names, menu tables, jobs, lessons and prompts. Hardcoded UI, text in images, voice and movies are separate. Missing bitmap glyphs use the engine fallback font when a pack is active. Font coverage, complex shaping and right-to-left layout are not guaranteed.
