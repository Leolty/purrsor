// Measures how much room a changed cat takes up, where it doesn't hold up the page.
import { measure } from './cat.js';
onmessage = ({ data: { id, pet } }) => postMessage({ id, table: measure(pet) });
