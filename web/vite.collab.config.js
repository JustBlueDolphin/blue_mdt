import { defineConfig } from 'vite'

// The server half of live documents: one CommonJS file FXServer loads as a server_script.
export default defineConfig({
    build: {
        ssr: 'collab/server.js',
        outDir: '../server/dist',
        emptyOutDir: true,
        target: 'node16',
        minify: false,
        rollupOptions: {
            output: { format: 'cjs', entryFileNames: 'collab.js' },
        },
    },
    ssr: { noExternal: true, target: 'node' },
})
