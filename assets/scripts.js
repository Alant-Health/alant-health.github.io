$(function () {
  $('[data-toggle="tooltip"]').tooltip()

  // The menu bar shows its small logo only once the large one on the photo has
  // scrolled out of view under the bar, which is 67px high
  var largeLogo = document.querySelector('.masthead-logo')
  if (largeLogo && 'IntersectionObserver' in window) {
    new IntersectionObserver(function (entries) {
      var visible = entries[entries.length - 1].isIntersecting
      $('#mainNav').toggleClass('is-past-logo', !visible)
    }, { rootMargin: '-67px 0px 0px 0px' }).observe(largeLogo)
  }
})
