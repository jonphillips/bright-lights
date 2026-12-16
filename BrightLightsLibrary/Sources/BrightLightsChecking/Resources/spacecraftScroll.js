// Scroll the public Spacecraft collection. The caller supplies the bounded step count.
return await (async () => {
  const maxSteps = __MAX_STEPS__;
  const cards = () => document.querySelectorAll('.eventColl-item');
  const challenged = () =>
    /^(just a moment|access denied|verify you are human)/i.test(document.title) ||
    !!document.querySelector('iframe[src*="recaptcha" i], iframe[src*="hcaptcha" i], iframe[src*="turnstile" i], #challenge-running, #challenge-stage, [name="_cf_chl_opt"]');
  const finished = () => {
    const end = document.querySelector('.paginationNoneLeft');
    return !!end && !end.classList.contains('scHidden');
  };
  const report = (stop, steps) => JSON.stringify({ stop, steps, items: cards().length });
  const wait = milliseconds => new Promise(resolve => setTimeout(resolve, milliseconds));
  const waitForGrowth = count => new Promise(resolve => {
    let minimum, deadline;
    const finish = () => {
      observer.disconnect();
      clearTimeout(minimum);
      clearTimeout(deadline);
      resolve();
    };
    const observer = new MutationObserver(() => {
      if (cards().length > count || challenged() || finished()) finish();
    });
    observer.observe(document.documentElement, { childList: true, subtree: true, attributes: true, attributeFilter: ['class', 'src'] });
    // Spacecraft hides its spinner when the request has finished. Give a slow request
    // the full four seconds, and finish after the minimum when it is already idle.
    minimum = setTimeout(() => {
      const spinner = document.querySelector('.paginationControls .progressSpinner');
      if (spinner?.classList.contains('scInvisible')) finish();
    }, 1000);
    deadline = setTimeout(finish, 4000);
  });

  let steps = 0;
  let grew = false;
  let unchangedSteps = 0;
  while (true) {
    if (challenged()) return report('challenge', steps);
    const current = cards();
    if (!current.length) return report('noControl', steps);
    if (finished()) return report('done', steps);
    if (steps >= maxSteps) return report('limit', steps);
    if (steps === 0) {
      await wait(1000);
      if (challenged()) return report('challenge', steps);
    }
    const count = current.length;
    current[count - 1].scrollIntoView({ block: 'end' });
    steps += 1;
    await Promise.all([waitForGrowth(count), wait(1000)]);
    if (challenged()) return report('challenge', steps);
    if (document.querySelector('.paginationError:not(.scHidden)')) return report('noGrowth', steps);
    if (finished()) return report('done', steps);
    if (cards().length > count) {
      grew = true;
      unchangedSteps = 0;
    } else {
      unchangedSteps += 1;
      if (!grew) return report('noGrowth', steps);
      if (unchangedSteps >= 2) return report('done', steps);
    }
  }
})();
