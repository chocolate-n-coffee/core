use hayai::*;
use std::time::Instant;

fn main() {
    let typing = match std::env::args().nth(1).as_deref() {
        Some("typing") => true,
        Some("scroll") => false,
        _ => std::process::exit(2),
    };
    run(WindowOptions {
        title: "Interaction".into(), width: 1080, height: 720,
        background: rgb(0xffffff), ..Default::default()
    }, move || {
        let lines = [(); 10].map(|_| signal(String::new()));
        let root = if typing {
            col().children(lines.map(|line| {
                text(move || line.get()).font(16., 400.).color(rgb(0x202020)).h(32.)
            }))
        } else {
            list(1_000_000, 32., |i| {
                text(format!("Record {:07}", i + 1)).font(16., 400.).color(rgb(0x202020)).h(32.)
            })
        };
        let mut times = Vec::with_capacity(241);
        let mut skipped = 0;
        on_frame(move |_| {
            let n = times.len();
            if n > 240 { return }
            if typing {
                assert_eq!(lines.iter().map(|s| s.get().len()).sum::<usize>(), n);
            } else if (root.scroll_position().1 - 64. * n as f32).abs() > 0.5 {
                // A render-thread acknowledgement may arrive on a later tick.
                skipped += 1;
                assert!(skipped < 1000, "step {n} offset {:?}", root.scroll_position());
                return;
            }
            times.push(Instant::now());
            if n == 240 {
                for (i, pair) in times.windows(2).enumerate() {
                    println!("{},{}", i + 1, (pair[1] - pair[0]).as_nanos());
                }
                eprintln!("extra callbacks {skipped}");
                quit();
            } else if typing {
                lines[n / 24].update(|s| s.push('a'));
            } else {
                root.scroll_to_row(2 * (n + 1), 0., false);
            }
        });
        root
    });
}
