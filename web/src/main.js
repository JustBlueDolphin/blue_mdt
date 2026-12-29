import { mount } from 'svelte'
import App from './App.svelte'
import './app.css'
import './watch.css'

// Only the development build can run with fictional data outside FiveM.
const inGame = typeof window.GetParentResourceName === 'function'
export default (inGame || import.meta.env.DEV)
    ? mount(App, { target: document.getElementById('app') })
    : null
