# Supplied SQLite structure audit — 2026-10-20

The supplied `db.db` was opened locally in read-only, immutable mode. No question text, explanations, answers, images, source database, or file paths were added to this repository or uploaded to QYNX services. The original NEO-QBANK repository and production environment were not modified.

| Check | Observed |
| --- | ---: |
| File size | 49,750,016 bytes |
| SQLite `PRAGMA quick_check` | `ok` |
| Questions | 3,659 |
| Answers | 19,551 |
| Subjects | 13 |
| Systems | 169 |
| Subject total / system total | 3,659 / 3,659 |
| Missing question stem or explanation | 0 / 0 |
| Questions with no answers | 0 |
| Answers referring to missing question | 0 |
| Questions with missing subject or system | 0 / 0 |
| Questions whose `corrAns` does not match exactly one `Answers.answerId` | 0 |
| Answer options per question | 3–12 (mean 5.34) |
| Questions with nonempty `mediaName` / `otherMedias` | 7 / 2,603 |
| Questions containing `<img` in stem / explanation | 532 / 1,664 |
| Questions with parent question reference | 56 |
| Existing `Tests`, `logs`, `flags` rows | 0 / 0 / 0 |

The major tables are `Questions`, `Answers`, `Subjects`, `Systems`, `SubjectsSystems`, `Refs`, `Tests`, `logs`, and `flags`; `Search` is a virtual text index with extension-specific metadata. The content schema is appropriate as an **offline input format** for a separate, rights-cleared ingestion process. A private R2 object containing the entire SQLite file is not a safe runtime delivery format. The source media directory was not supplied, so media file existence, byte counts, formats and HTML image rendering remain unverified. Search index compatibility is also not part of this structural check.

For QYNX, map taxonomy into an aggregate catalog, create server-side selected blocks, and keep each user's answers, bookmarks, sessions and progress in the isolated Supabase project. Deliver only the current question and authorized media through a Worker and private R2 binding. Do not store a full database under Android app data or include it in the APK. The question bank must have original or licensed commercial reuse rights before uploading or distributing its content.
