# Status

**Status:** active, 2026-12-27

`unicode_transform` implements the CLDR transform specification and ships the CLDR 49 rule files. Release 1.2.1 corrects `Latin-ASCII`, which removed combining marks from Greek and Cyrillic text.

Almanac 0.1.0 accepts `~> 1.2` and finds unaccented Greek names only because of that defect. Its next release folds those names itself, and follows 1.2.1.
