// Made with AI. A registry outage says nothing about whether a plate is registered.
export function lookupMessage(code) {
    return {
        integration_unavailable: 'Vehicle registration is unavailable. The plate or VIN could not be checked.',
        integration_failed: 'The vehicle registry did not return a reliable result. Try again later.',
        ambiguous_plate: 'More than one vehicle has this plate. Check the registrations before using it.',
        not_found: 'No registration found. Check the plate or VIN.',
        bad_request: 'Enter a plate of up to 8 letters, numbers or spaces, or a 17-character VIN.',
    }[code]
}
