/** What a visitor can do now. Change this one value when Inkan is out, and every place on the site follows. */
type Release = { state: 'soon' } | { state: 'out'; install: string }

export const release: Release = { state: 'soon' }
