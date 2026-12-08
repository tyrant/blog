// Enhances the admin's Select2 widgets: the blog post form's tag multi-select
// and the quotation form's Substack user picker. Uses its own bundled jQuery
// (Comfy's legacy widgets run on the global one); the two coexist fine since
// Select2 only ever touches the selects below.
import $ from 'jquery'
import select2 from 'select2'

// select2's CommonJS entry is a lazy factory — it only attaches $.fn.select2
// once called with (window, jQuery); a bare `import 'select2'` is a no-op.
// Call it only here: a second call would register the plugin twice.
select2(window, $)

const WIDGETS = {
  '.js-tags-select': tagsSelect,
  // Single select over every Substack user; Select2's search box filters the
  // options client-side. The blank option + allowClear lets the author be unset.
  // Its placeholder comes from the <select>'s data-placeholder.
  '.js-substack-user-select': ($select) => $select.select2({ width: '100%', allowClear: true })
}

// Searches Tag#index as you type, so tags added since the page loaded show up,
// and offers "Create tag …" (via Tag#create) for a name no tag has yet.
function tagsSelect($select) {
  const url = $select.data('tagsUrl')
  const chosenNames = () => $select.find('option:selected').toArray().map((option) => option.text.toLowerCase())
  const named = (name) => (item) => item.text.toLowerCase() === name.toLowerCase()

  $select.select2({
    width: '100%',
    placeholder: 'Add tags…',
    closeOnSelect: false,
    tags: true,
    ajax: {
      url,
      dataType: 'json',
      delay: 150,
      data: (params) => ({ q: params.term }),
      // Chosen tags are left out, else Select2 highlights one first and Enter just closes the list.
      processResults: (tags) => {
        const chosen = new Set($select.val())
        return { results: tags.filter((tag) => !chosen.has(String(tag.id))).map((tag) => ({ id: tag.id, text: tag.name })) }
      }
    },
    createTag: ({ term }) => {
      const name = $.trim(term)
      // Prefixed so a numeric name like "42" can't collide with tag 42's option.
      return name === '' || chosenNames().includes(name.toLowerCase()) ? null : { id: `new:${name}`, text: name, newTag: true }
    },
    // Last rather than Select2's default first, so Enter still picks an existing match.
    insertTag: (results, tag) => { if (!results.some(named(tag.text))) results.push(tag) },
    templateResult: (item) => (item.newTag ? `Create tag “${item.text}”` : item.text)
  })

  $select.on('select2:select', ({ params: { data } }) => {
    // Select2 only empties its search box on close, and closeOnSelect keeps the list open.
    $select.next('.select2-container').find('.select2-search__field').val('').trigger('input')
    if (data.newTag) createTag($select, url, data)
    else sortChosen($select)
  })
}

// Keeps the chosen tags in alphabetical order, as the dropdown lists them. Select2
// shows selections in option order, and each newly picked tag is appended last.
function sortChosen($select) {
  const options = $select.find('option').toArray()
  options.sort((a, b) => a.text.localeCompare(b.text, undefined, { sensitivity: 'base' }))
  $select.append(options).trigger('change')
}

// Swaps the placeholder option Select2 made from the typed name for the created
// tag, so the form never submits a name where a tag id belongs.
async function createTag($select, url, data) {
  const $error = $select.closest('.tags-widget').find('.js-tags-error').text('')
  $select.find('option[data-select2-tag]').remove()
  $select.trigger('change')
  try {
    const response = await fetch(url, {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        Accept: 'application/json',
        'X-CSRF-Token': document.querySelector('meta[name="csrf-token"]')?.content
      },
      body: JSON.stringify({ tag: { name: data.text } })
    })
    const body = await response.json().catch(() => ({}))
    if (!response.ok) throw new Error(body.errors?.join(', ') || `HTTP ${response.status}`)
    $select.append(new Option(body.name, body.id, true, true))
    sortChosen($select)
  } catch (error) {
    $error.text(`Couldn’t create tag “${data.text}”: ${error.message}`)
  }
}

function initSelect2Widgets() {
  Object.entries(WIDGETS).forEach(([selector, init]) => {
    $(selector).each(function () {
      const $select = $(this)
      if ($select.hasClass('select2-hidden-accessible')) return // already initialised
      init($select)
    })
  })
}

$(initSelect2Widgets)
document.addEventListener('turbolinks:load', initSelect2Widgets)
document.addEventListener('turbo:load', initSelect2Widgets)
