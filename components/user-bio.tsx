// Demo for the semgrep check (outline slide 13, rule pack p/react): HTML from a prop is
// rendered without sanitizing, so a user-written bio can inject scripts (XSS).
// Lint, typecheck and tests pass; only semgrep (SAST) catches it.

export function UserBio(props: { bioHtml: string }) {
  return <div dangerouslySetInnerHTML={{ __html: props.bioHtml }} />;
}
