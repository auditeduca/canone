// Isolated build using the existing pinned React/Vite installation. Never deploy.
import {fileURLToPath} from 'node:url';
const root=fileURLToPath(new URL('./',import.meta.url));
const dep=name=>fileURLToPath(new URL('../../source-s22/app/node_modules/'+name,import.meta.url));
export default {root,base:'./',resolve:{alias:[{find:/^react$/,replacement:dep('react/index.js')},{find:/^react-dom\/client$/,replacement:dep('react-dom/client.js')}]},build:{outDir:'dist-test',emptyOutDir:true,sourcemap:false}};
