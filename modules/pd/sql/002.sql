-- Plain qualifications and existing history keep their original meaning.
ALTER TABLE blue_mdt_pd_catalog ADD COLUMN specialty_ranks TEXT;
ALTER TABLE blue_mdt_pd_events ADD COLUMN specialty_rank TINYINT UNSIGNED;
ALTER TABLE blue_mdt_pd_events ADD COLUMN specialty_title VARCHAR(40);
ALTER TABLE blue_mdt_pd_events ADD COLUMN previous_title VARCHAR(40);
