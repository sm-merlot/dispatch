import 'package:client/chat/picture_job.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  (PictureStage, String, String, int, int, int, int?)? read(String text) => switch (PictureJob.parse(text)) {
        null => null,
        final j => (j.stage, j.model, j.nth, j.ahead, j.step, j.steps, j.left?.inSeconds),
      };

  test('what the picture bot says of a job', () {
    expect(read('Starting'), (PictureStage.starting, '', '', 0, 0, 0, null));
    expect(read('Queued (2 ahead)'), (PictureStage.queued, '', '', 2, 0, 0, null));
    expect(read('The M4 is off. This waits until it is on.'), (PictureStage.off, '', '', 0, 0, 0, null));
    expect(read('Loading model, about 1 min 5 s left'), (PictureStage.loading, '', '', 0, 0, 0, 65));
    expect(read('Step 3/8, about 12 s left\naesgcm://files.example.org/a.jpg#00'), (PictureStage.drawing, '', '', 0, 3, 8, 12));
    expect(read('qwen-fast (2 of 3): Step 1/6'), (PictureStage.drawing, 'qwen-fast', '2/3', 0, 1, 6, null));
    expect(PictureJob.parse('Step 6/6')!.done, 1);
    expect(PictureJob.parse('Loading model')!.done, isNull);
  });

  test('a job that is over is none, and neither is other text', () {
    for (final text in ['Done with krea in 20 s, seed 7', 'Failed: The M4 was disconnected', 'Cancelled', 'Step 3', 'Starting now', 'Updating the M4', '']) {
      expect(PictureJob.parse(text), isNull, reason: text);
    }
  });
}
