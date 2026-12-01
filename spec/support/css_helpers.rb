# frozen_string_literal: true

module CssHelpers
  # Hides every current and future match with `visibility: hidden`. A constructed
  # stylesheet is used because the CSP blocks injected <style> elements, and
  # elements rendered later (a modal body, a new nested subform) must match too.
  def hide_with_css(selector)
    execute_script(<<~JS)
      const sheet = new CSSStyleSheet()
      sheet.replaceSync(#{"#{selector} { visibility: hidden }".to_json})
      document.adoptedStyleSheets = [...document.adoptedStyleSheets, sheet]
    JS
  end

  def focus_visible?
    page.evaluate_script(<<~JS)
      document.activeElement !== document.body &&
        document.activeElement.checkVisibility({ visibilityProperty: true })
    JS
  end
end

RSpec.configure { it.include CssHelpers, type: :request }
