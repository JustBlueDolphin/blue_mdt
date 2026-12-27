-- Made with AI. Register permissions once. Public callbacks never take a client-provided actor.
local mdt = require 'server.mdt'
local all = { police = 0, ems = 0, doj = 0, civil = 0, lawyer = 0 }
local leads = { police = 3, ems = 3, doj = 1, civil = 2, lawyer = 2 }
local reviewers = { police = 2, ems = 2, doj = 1, civil = 1, lawyer = 1 }

mdt.permission('applications.view', 'Use applications', 'Find available forms and track your applications in the MDT.',
    { category = 'Applications', default = all })
mdt.permission('applications.create', 'Create forms', 'Create department forms with Edit forms.',
    { category = 'Applications', default = leads })
mdt.permission('applications.edit', 'Edit forms', 'Edit permitted department forms and open or close submissions.',
    { category = 'Applications', default = leads })
mdt.permission('applications.responses', 'View responses', 'Read applicant answers when allowed by the form’s viewer settings.',
    { category = 'Applications', default = reviewers })
mdt.permission('applications.review', 'Review responses', 'Decide permitted responses and leave private review notes. Requires View responses.',
    { category = 'Applications', default = reviewers })

require 'modules.applications.public'
require 'modules.applications.manage'
require 'modules.applications.review'
