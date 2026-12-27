// Static service references only. Staff, permissions and paid grades come from the server.
import profiles from './services.json' with { type: 'json' }

export const services = profiles
export const byCode = code => services.find(service => service.short === code)

const key = value => String(value ?? '').trim().toLowerCase().replace(/[^a-z0-9]/g, '')
const fallback = { police: 'LSPD', ems: 'LSEMS', doj: 'DOJ', lawyer: 'LAW', civil: 'CITY' }

export function matchService(dept) {
    if (!dept) return
    const pool = services.filter(service => service.type === dept.type)
    const name = key(dept.name)
    const short = key(dept.short)
    const jobs = Array.isArray(dept.jobs) ? dept.jobs.map(j => key(j.job)) : Object.keys(dept.jobs ?? {}).map(key)
    // SASP is State Police on Blue and State Parks on some other servers. A full name wins.
    return pool.find(p => key(p.name) === name) ??
        pool.find(p => key(p.short) === short) ??
        pool.find(p => p.aliases?.includes(short)) ??
        pool.find(p => jobs.some(job => job === key(p.short) || p.aliases?.includes(job)))
}

export const serviceFor = dept => matchService(dept) ?? byCode(fallback[dept?.type] ?? 'LSPD')

// Keep training roles editable. These are suggested unit ladders, independent of payroll grades.
const ladders = {
    FTO: ['Trainee', 'Field Training Officer', 'Field Training Instructor', 'Field Training Supervisor', 'Field Training Lead'],
    FTI: ['Instructor Trainee', 'Field Training Instructor', 'Lead Instructor'],
    'Air Support': ['Observer', 'Pilot', 'Flight Instructor', 'Air Support Lead'],
    'Fixed-Wing': ['Trainee Pilot', 'Pilot', 'Check Pilot', 'Flight Lead'],
    'CID Detective': ['Trainee', 'Detective', 'Senior Detective', 'Detective Supervisor', 'Head of Detectives'],
    SWAT: ['Trainee', 'Operator', 'Senior Operator', 'Team Leader', 'SWAT Commander'],
    Speed: ['Trainee', 'Speed Officer', 'Senior Speed Officer', 'Speed Supervisor', 'Head of Speed'],
    K9: ['Trainee Handler', 'Handler', 'Senior Handler', 'K9 Lead'],
    Dispatch: ['Trainee', 'Dispatcher', 'Senior Dispatcher', 'Shift Lead', 'Head of Dispatch'],
    'Search and Rescue': ['Trainee', 'Rescuer', 'Rescue Technician', 'Rescue Lead'],
    Fire: ['Recruit', 'Firefighter', 'Crew Leader', 'Fire Captain'],
    Flight: ['Flight Trainee', 'Flight Medic', 'Flight Instructor', 'Flight Lead'],
    'Critical Care': ['Trainee', 'Critical Care Medic', 'Clinical Lead'],
    HAZMAT: ['Trainee', 'Technician', 'Team Leader', 'Incident Commander'],
    'Bolingbroke Rapid Response Team': ['Trainee', 'Operator', 'Team Leader', 'Commander'],
    'Bolingbroke Rehabilitation Officers': ['Trainee', 'Rehabilitation Officer', 'Rehabilitation Lead'],
    'Medical Operations DOC': ['Doctor', 'Senior Doctor', 'Medical Lead'],
    'Animal Handler': ['Trainee', 'Handler', 'Senior Handler', 'Lead Handler'],
    GLADGE: ['Farm Hand', 'Caretaker', 'Senior Caretaker', 'Lead Caretaker'],
}
const expansions = {
    FTO: 'Field Training Officer', FTI: 'Field Training Instructor',
    FIST: 'F.I.S.T.', HEAT: 'H.E.A.T.', SWAT: 'S.W.A.T.', 'CID Detective': 'Detective',
}
const operators = new Set(['Motor', 'Marine', 'FIST', 'HEAT', 'Off-Road Interceptor', 'Protective detail', 'Lifeguard'])
export const certLabel = name => ['FTO', 'FTI'].includes(name) ? expansions[name] + ' (' + name + ')' : name
export function savedCertification(catalog, name) {
    const matches = [name, expansions[name]].filter(Boolean).map(key)
    return catalog?.find(row => matches.includes(key(row.name)))
}

export function certificateDraft([name, requirement]) {
    const ranks = ladders[name] ?? (operators.has(name)
        ? ['Trainee', 'Operator', 'Instructor', 'Unit Lead'] : [])
    return { name, description: 'Requires ' + requirement + '.', days: 0, ranks: [...ranks] }
}

// A preset is limited to the fields a user can edit when naming a new department.
// Never overwrite a job mapping, administrator, duty preference or existing department.
export function serviceDetails(code) {
    const service = byCode(code)
    if (!service) return
    const { name, short, type, colour } = service
    return { name, short, type, colour }
}
