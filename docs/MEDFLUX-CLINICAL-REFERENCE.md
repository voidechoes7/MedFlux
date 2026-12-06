# MedFlux clinical reference

The offline reference adds an independently sourced index organized by system, collection, language, and alphabet. The app presents bundled summaries through the existing reader. Saved articles, marks and recent entries use the device's current MedFlux library account. A translated entry is linked when the source provides a corresponding topic.

The inputs are the public-domain health-topic and Genetics summaries from MedlinePlus, National Library of Medicine. The assets preserve the summary text, section headings and lists in plain text. The app displays source attribution and a link to the original page. Third-party links, ads, encyclopedia content, images, and drug sheets are outside the input fields. The source's edition applies to general health topics. The Genetics snapshot was refreshed separately.

- [Rights and source credit](https://medlineplus.gov/about/using/usingcontent/)
- [Health-topic XML distribution](https://medlineplus.gov/xml.html)
- [Genetics XML distribution](https://medlineplus.gov/about/developers/geneticsdatafilesapi/)

## Rebuild the offline package

Download a current health-topic ZIP from the official XML distribution and the Genetics summaries XML from the official Genetics data page. Save and record their SHA-256 digests. Run `python3 tools/import_nlm_reference.py topics.zip ghr-summaries.xml assets/study/reference`. Rebuild the Android, Windows and web releases after verifying the index and source counts. The importer uses only the summary and indexing fields and keeps the stable source identifiers used by bookmarks.

The first bundle uses the December 5, 2026 health-topic snapshot (`c1ddb16ff00d766692471ba71ae05ab9c41c363cdb1e5e5afff3386f8a51f959`) and the Genetics XML retrieved December 6, 2026 (`7500d1ce01165894f12d9aa9c5f49d52c595bc31ca3952c2b293c0d2dda174de`).

Bank updates separately reads MedFlux catalog metadata. The reference reader uses bundled files, and updating these files is independent of publishing a new question catalog.
