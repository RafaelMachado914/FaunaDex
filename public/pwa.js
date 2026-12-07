// Instala o shell local. Não interfere na sessão OAuth ou nas requisições da IA.
if ('serviceWorker' in navigator) {
  window.addEventListener('load', () => {
    navigator.serviceWorker.register('/sw.js').catch(err => console.warn('FaunaDex PWA:', err.message));
  });
}
