-- 002: whether a discovery request was made as a party of the document (a defense attorney on the case) rather
-- than by its owning department. A party's request is shared only while they are still on the case.
ALTER TABLE `blue_mdt_courts_discovery` ADD COLUMN `as_party` TINYINT NOT NULL DEFAULT 0;
