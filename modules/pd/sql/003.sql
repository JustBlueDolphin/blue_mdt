-- Existing catalogues and files were police-only. Retyping a department must never
-- hand its previous service's private notes or certifications to a different service.
ALTER TABLE blue_mdt_pd_catalog
    ADD COLUMN department_type VARCHAR(16) NOT NULL DEFAULT 'police',
    DROP INDEX department_name,
    ADD UNIQUE KEY department_name (department_id, department_type, name);

ALTER TABLE blue_mdt_pd_events
    ADD COLUMN department_type VARCHAR(16) NOT NULL DEFAULT 'police',
    DROP INDEX training_request,
    ADD UNIQUE KEY training_request (department_id, department_type, author, request_id);
