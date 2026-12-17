// Home wall posts: code, curl and ```fenced``` blocks are shown as code.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:thinklet/post_body.dart';

void main() {
  test('looks like code: commands, JSON, indented snippets', () {
    expect(looksLikeCode("curl -X POST https://api.x.com -d '{}'"), isTrue);
    expect(looksLikeCode('{\n  "a": 1\n}'), isTrue);
    expect(looksLikeCode('git push origin main'), isTrue);
    expect(looksLikeCode('if (x) {\n  y();\n}\nz;'), isTrue);
    expect(looksLikeCode('Good morning everyone'), isFalse);
    expect(looksLikeCode('Meeting at 5.\nBring the notes.\nThanks!'), isFalse);
  });

  test('fenced blocks split into text and code, language kept', () {
    final parts = postParts('Try this:\n```bash\nnpm i\nnpm test\n```\nWorks!');
    expect(parts.map((p) => p.code), [false, true, false]);
    expect(parts[0].text, 'Try this:');
    expect(parts[1].text, 'npm i\nnpm test');
    expect(parts[1].lang, 'bash');
    expect(parts[2].text, 'Works!');
    // An unclosed fence runs to the end.
    expect(postParts('```\nconst a = 1;').single.text, 'const a = 1;');
  });

  testWidgets('a curl post shows as a code block with whitespace kept', (
    tester,
  ) async {
    const curl = "curl https://api.example.com \\\n  -H 'Accept: json'";
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: PostBody(curl))),
    );
    expect(find.byType(CodeBlock), findsOneWidget);
    expect(find.text('CURL'), findsOneWidget);
    final text = tester.widget<SelectableText>(find.byType(SelectableText));
    expect(text.data, curl); // indentation and line breaks unchanged
    expect(find.bySemanticsLabel('Copy code'), findsOneWidget);
  });

  testWidgets('long posts collapse with Show more', (tester) async {
    final body = List.generate(30, (i) => 'line $i').join('\n');
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: SingleChildScrollView(child: PostBody(body))),
      ),
    );
    expect(find.text('Show more (30 lines)'), findsOneWidget);
    expect(find.textContaining('line 29'), findsNothing);
    await tester.tap(find.text('Show more (30 lines)'));
    await tester.pump();
    expect(find.textContaining('line 29'), findsOneWidget);
  });
}
