import { mount } from 'svelte'
import App from './App.svelte'
import './app.css'
import './watch.css'

// FiveM supplies the in-game NUI bridge. A plain page has no MDT session.
const inGame = typeof window.GetParentResourceName === 'function'
export default inGame ? mount(App, { target: document.getElementById('app') }) : null
