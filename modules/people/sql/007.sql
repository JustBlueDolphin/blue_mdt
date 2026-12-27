-- Negotiation rules and the terms that actually applied on the day.
-- NULL keeps existing settings and historical sentences valid.
ALTER TABLE blue_mdt_people_settings ADD COLUMN terms LONGTEXT NULL;
ALTER TABLE blue_mdt_people_sentences ADD COLUMN outcome LONGTEXT NULL;
