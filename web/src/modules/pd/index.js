import { session } from '$lib/session.svelte.js'
import { trainingDepartment } from './scope.js'

function page(id, title, permission, police) {
    return {
        id, title, permission, icon: police ? 'badge' : 'book', single: true,
        load: () => import('./Command.svelte'),
        available: () => {
            const dept = trainingDepartment()
            return !!dept && (dept.type === 'police') === police &&
                session.modules.includes('roster') && session.modules.includes('officer')
        },
        nav: { section: 'Department', order: 305 },
    }
}

export default {
    pages: [
        page('pd', 'PD Command', 'pd.view', true),
        page('staff', 'Department training', 'staff.view', false),
    ],
}
