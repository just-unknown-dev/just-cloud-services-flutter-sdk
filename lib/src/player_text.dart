/// What the data API refuses in the text players write: a community game's
/// title and description, a comment or reply, a report's note
/// (docs/design/community.md, docs/design/comments.md).
library;

/// As the server refuses in a player's text: control characters (line
/// breaks aside, which only some text may have: check those apart), and
/// characters that change how the text around them shows or show as
/// nothing, emoji's parts aside. The server refuses a few more, and in a
/// community game's card and levels too.
final refusedCharacters = RegExp(
  r'[\u0000-\u0009\u000B-\u001F\u007F-\u009F]|'
  r'[\u00AD\u034F\u061C\u115F\u1160\u17B4\u17B5\u180B-\u180F\u200B\u200C'
  r'\u200E\u200F\u2028\u2029\u202A-\u202E\u2060-\u2064\u2066-\u206F'
  r'\u3164\uFEFF\uFFA0\uFFF9-\uFFFB]',
);
