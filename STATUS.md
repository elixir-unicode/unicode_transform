# Status

**Status:** active, 2026-12-27

**Next release:** 1.2.1
**Blocked on:** almanac > 0.1.0

`unicode_transform` implements the CLDR transform specification and ships the CLDR 49 rule files. Release 1.2.0 is on hex.

Release 1.2.1 corrects `Latin-ASCII`, which removed combining marks from Greek and Cyrillic text. Almanac 0.1.0 accepts `~> 1.2` and finds unaccented Greek names only because of that defect, so the Almanac release that folds them itself has to be published first.
