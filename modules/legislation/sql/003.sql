-- 003: a bill City Hall submitted belongs to justice until it is sent back. `origin` keeps whose it was and who could see it.
ALTER TABLE `blue_mdt_legislation_bills` ADD COLUMN `origin` LONGTEXT NULL, ADD COLUMN `return_reason` VARCHAR(500) NULL;
