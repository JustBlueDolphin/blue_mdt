// Made with AI. Preview the server's locked check without exposing payroll amounts.
export function affectedOverrides(overrides, department, jobs) {
    return overrides.filter(({ job, level, department: owner }) => {
        const before = department.jobs.find(j => j.job === job)
        const after = jobs.find(j => j.job === job)
        if (owner !== department.id) return !before && !!after
        return before && (!after || (after.minGrade > before.minGrade && after.minGrade > level))
    })
}
