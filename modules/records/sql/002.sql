-- Records 002: list indexes that cover the whole sort. Lists order by (date, number); InnoDB's implicit
-- suffix is the primary key (id), not number, so the date-only indexes left a filesort. The new composite
-- indexes replace the ones they extend.
ALTER TABLE `blue_mdt_reports`
    ADD KEY `created_number` (`created_at`, `number`),
    ADD KEY `status_created_number` (`status`, `created_at`, `number`),
    ADD KEY `kind_created_number` (`kind`, `created_at`, `number`),
    DROP KEY `created`,
    DROP KEY `status_created`;

ALTER TABLE `blue_mdt_cases`
    ADD KEY `updated_number` (`updated_at`, `number`),
    ADD KEY `status_updated_number` (`status`, `updated_at`, `number`),
    ADD KEY `priority_updated_number` (`priority`, `updated_at`, `number`),
    DROP KEY `updated`,
    DROP KEY `status_updated`,
    DROP KEY `priority_updated`;

ALTER TABLE `blue_mdt_evidence`
    ADD KEY `updated_number` (`updated_at`, `number`),
    ADD KEY `status_updated_number` (`status`, `updated_at`, `number`),
    ADD KEY `kind_updated_number` (`kind`, `updated_at`, `number`),
    DROP KEY `updated`,
    DROP KEY `status_updated`;
