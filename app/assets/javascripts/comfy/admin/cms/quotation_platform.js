// The quotation form shows the fields for the chosen platform: a Substack
// quotation reads its author and post from the comment, the others are typed in.
document.addEventListener('change', (event) => {
  const select = event.target.closest('.js-quotation-platform')
  if (!select) return
  select.form.querySelectorAll('[data-platforms]').forEach((group) => {
    group.hidden = !group.dataset.platforms.split(' ').includes(select.value)
  })
})
