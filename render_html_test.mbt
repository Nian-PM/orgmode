///|
test "render_html escapes XSS characters and emits semantic HTML" {
  let src =
    #|#+TITLE: Safe <Org> & HTML
    #|
    #|* TODO Check ~<script>alert(1)</script>~ :sec:
    #|
    #|| Col A | Col B |
    #||-------+-------|
    #|| 1 < 2 | A & B |
  let doc = @orgmode.parse(src)
  let html = @orgmode.render_html(doc)
  assert_true(html.contains("<h1>Safe &lt;Org&gt; &amp; HTML</h1>"))
  assert_true(html.contains("<span class=\"org-todo\">TODO</span>"))
  assert_true(
    html.contains("<code>&lt;script&gt;alert(1)&lt;/script&gt;</code>"),
  )
  assert_true(!html.contains("<script>"))
  assert_true(html.contains("<thead>"))
  assert_true(html.contains("<td>1 &lt; 2</td><td>A &amp; B</td>"))
}
