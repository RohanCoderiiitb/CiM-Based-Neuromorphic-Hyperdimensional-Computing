# Why SNN + HDC on this chip, and what it is for

## 1. The application to state in the paper

**Always-on gesture and sign-language recognition on battery-powered devices that use an event camera.**

Concrete settings:
- **Touchless control**: hand gestures to control AR/VR glasses, wearables, smart-home panels, or a car's in-cabin controls (DVS-Gesture).
- **Sign-language assistance**: recognising American Sign Language letters on a phone or wearable for deaf and hard-of-hearing users (ASL-DVS, 24 classes, large chip).
- **Simple visual wake-up / tagging**: recognising a small set of known shapes or symbols, such as digits (N-MNIST), before waking a bigger processor.

Why this application fits the chip:
- The event camera only sends pixels that change, so the chip has little to do when nothing moves. That suits an always-on device.
- The chip needs about 2–6 mW while classifying and about 0.2–0.3 mW when idle, which suits a small battery.
- One inference takes 73 µs to 1.4 ms, well under the time a gesture takes, so the result feels instant.
- The class patterns are stored separately from the SNN. A new user's gesture or a new sign can be added by writing a new class pattern, without retraining the SNN. The training is done off chip; the chip only stores the result.

## 2. Why HDC helps here

- **The classifier becomes a bit comparison.** Each class is a stored binary pattern. Classifying means counting how many spike bits agree with each pattern. On our chip this is a read of the ReRAM class array (an AND and a count), using the same sense channels as the SNN crossbar. No multiplier and no multi-bit ADC is needed.
- **It keeps the timing information.** NeuroHDC's hypervector is every neuron's spike at every timestep, side by side (neurons × timesteps bits). Nothing is averaged away, so only 20 to 40 neurons are needed.
- **It tolerates analog errors.** A few wrong bits barely change which class has the most agreeing bits. HyperSpikeASIC reports an HDC classifier about 31× more robust to bit errors than an SNN classifier. This matters for an analog ReRAM read.
- **Classes are cheap to add or change.** A new class is one more stored pattern. This is the one-shot and few-shot learning that NeuroHDC and Spiking-HDC demonstrate.
- **It can reject unknown inputs.** If no class pattern agrees well enough, the input can be flagged as unknown. Kinavuidi et al. (2026) show this on DVS-Gesture. Our chip would need to output the top score, or the gap between the top two scores, to do this.

## 3. What we would use without HDC, and why it would not be better

| Alternative | How it would work | Why it is worse on this chip |
|---|---|---|
| **Deeper SNN with one output neuron per class** (rate or first-spike decoding) | 2 or 3 spiking layers; the class is the output neuron that fires most, or first | More layers mean more crossbar arrays, more reads and more neuron state. HyperSpikeASIC shows a single SNN layer is not accurate enough without HDC. Counting spikes also throws away when they happened. NeuroHDC's two-layer SNN baseline (35 neurons) uses more energy and is less accurate than NeuroHDC (20 neurons). |
| **SNN plus a normal fully connected (MLP) classifier** | Multi-bit weights multiply the spike counts or membrane potentials | Multi-bit inputs and weights need DACs or bit-serial passes and wider ADCs in a crossbar. Adding a class means retraining with backpropagation. Errors in an analog read change the result more. |
| **Frame CNN** (stack events into images and run a CNN) | Dense convolutions on every frame | It loses the event camera's sparsity: every pixel is processed even when nothing changed. Far more weights and multiply-accumulates, so far more energy and memory. |
| **HDC alone on raw events** (no SNN) | Encode pixels directly into hypervectors | Accuracy drops sharply: HyperSpikeASIC reports about 57 % average accuracy for HDC alone against about 94 % with an SNN. It also needs a stored random vector per pixel, which makes the model large (EventHD: 570 kB). |

## 4. Why SNN + HDC, and not one of them alone

- **The SNN does the part HDC is bad at.** It turns raw, noisy events into a small number of meaningful spikes, and it remembers what happened earlier in the recording through its membrane potential.
- **HDC does the part the SNN is bad at.** It turns those spikes into a decision with simple bit comparisons, without extra spiking layers and with cheap class updates.
- **Both halves suit compute-in-memory.**
  - Spikes and counter bit-planes are on/off. They switch crossbar rows directly, with no DAC.
  - HDC class patterns are binary. They are read with the same on/off rows and the same small sense levels (0 to 5).
  - So one type of analog read serves both stages. A MAC-heavy classifier would need wider ADCs or a separate digital datapath.
- **The result** is a small chip (0.385 mm² and 0.904 mm²) with 20 to 40 neurons. Its accuracy is close to digital designs that use hundreds to thousands of neurons.
