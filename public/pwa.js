// Atualiza o shell sem forçar recarga durante uma batalha ou login.
if ('serviceWorker' in navigator) {
  window.addEventListener('load', async () => {
    try {
      const registration = await navigator.serviceWorker.register('/sw.js',{updateViaCache:'none'});
      registration.update().catch(()=>{});
    } catch(err) { console.warn('FaunaDex PWA:',err.message); }
  });
}
