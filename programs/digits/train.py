"""Train the digit recognizer and save its weights for the processor.

    python3 train.py FOLDER_WITH_MNIST        writes weights.h

MNIST is a public set of 70,000 handwritten digits: 60,000 to learn from and
10,000 kept aside for testing. Needs only numpy.

The network has two layers:
    14 x 14 = 196 pixels  ->  32 neurons  ->  10 scores, one per digit

Training uses ordinary decimal numbers. The processor has only integers, so at
the end every weight is scaled and rounded to a whole number from -127 to 127.
"""
import gzip
import os
import sys

import numpy as np

HIDDEN = 32
EPOCHS = 40
HERE = os.path.dirname(os.path.abspath(__file__))


def load(folder, name):
    images = gzip.open(os.path.join(folder, name + "-images-idx3-ubyte.gz")).read()
    labels = gzip.open(os.path.join(folder, name + "-labels-idx1-ubyte.gz")).read()
    return (np.frombuffer(images, np.uint8, offset=16).reshape(-1, 28, 28),
            np.frombuffer(labels, np.uint8, offset=8))


def shrink(images):
    """28 x 28 to 14 x 14: each new pixel is the average of a 2 x 2 block."""
    x = images.astype(np.int32)
    total = x[:, ::2, ::2] + x[:, 1::2, ::2] + x[:, ::2, 1::2] + x[:, 1::2, 1::2]
    return (total >> 2).reshape(-1, 196)


def train(images, labels):
    rng = np.random.default_rng(2277)
    # Also learn from copies moved by one pixel, because nobody draws a digit
    # in exactly the same place twice
    versions = [shrink(np.roll(images, (dy, dx), (1, 2))).astype(np.float32) / 255
                for dy in (-1, 0, 1) for dx in (-1, 0, 1)]
    params = [rng.normal(0, 0.1, (196, HIDDEN)), np.zeros(HIDDEN),
              rng.normal(0, 0.1, (HIDDEN, 10)), np.zeros(10)]
    params = [p.astype(np.float32) for p in params]
    mean = [np.zeros_like(p) for p in params]        # for the Adam method
    square = [np.zeros_like(p) for p in params]
    step, batch = 0, 100
    for epoch in range(EPOCHS):
        rate = 0.001 * (1 + np.cos(np.pi * epoch / EPOCHS)) + 1e-5
        order = rng.permutation(len(images))
        for start in range(0, len(order), batch):
            pick = order[start:start + batch]
            x = versions[rng.integers(9)][pick]
            w1, b1, w2, b2 = params
            hidden = np.maximum(x @ w1 + b1, 0)
            score = hidden @ w2 + b2
            error = np.exp(score - score.max(1, keepdims=True))
            error /= error.sum(1, keepdims=True)
            error[np.arange(len(pick)), labels[pick]] -= 1
            error /= len(pick)
            back = (error @ w2.T) * (hidden > 0)
            slopes = [x.T @ back, back.sum(0), hidden.T @ error, error.sum(0)]
            step += 1
            for i, slope in enumerate(slopes):
                mean[i] = 0.9 * mean[i] + 0.1 * slope
                square[i] = 0.999 * square[i] + 0.001 * slope * slope
                params[i] -= rate * (mean[i] / (1 - 0.9 ** step)
                                     / (np.sqrt(square[i] / (1 - 0.999 ** step)) + 1e-8))
            np.clip(params[0], -1, 1, out=params[0])  # small range: finer rounding
            np.clip(params[2], -1, 1, out=params[2])
    return params


def to_integers(params, images):
    """Scale and round the weights. Return integer weights, biases and shift."""
    w1, b1, w2, b2 = params
    scale1 = 127 / np.abs(w1).max()
    scale2 = 127 / np.abs(w2).max()
    q1 = np.round(w1 * scale1).astype(np.int32)
    q2 = np.round(w2 * scale2).astype(np.int32)
    c1 = np.round(b1 * scale1 * 255).astype(np.int32)
    # Shift the first layer's totals right so that they fit in 0 to 255
    total = images @ q1 + c1
    shift = 0
    while np.quantile(np.maximum(total, 0) >> shift, 0.9995) > 255:
        shift += 1
    c2 = np.round(b2 * scale2 * scale1 * 255 / 2 ** shift).astype(np.int32)
    return q1, c1, q2, c2, shift


def classify(network, images):
    """The exact integer steps that the processor performs. images: N x 196."""
    q1, c1, q2, c2, shift = network
    hidden = np.clip((images @ q1 + c1) >> shift, 0, 255)
    return hidden @ q2 + c2


def with_bias(weights, bias):
    """Add the bias as two more rows of weights, for the accelerator.

    bias = 255 x first row + 1 x second row, and each fits in one byte.
    Zeros at the end make every row a whole number of 4-byte words.
    """
    first = np.round(bias / 255).astype(np.int32)
    table = np.vstack([weights, first, bias - 255 * first])
    assert np.abs(table).max() <= 127, "a bias is too large for the accelerator"
    return np.pad(table, ((0, 0), (0, -table.shape[1] % 4)))


def rows(values, columns):
    text = [", ".join(f"{v:4d}" for v in values[i:i + columns])
            for i in range(0, len(values), columns)]
    return ",\n    ".join(text)


def table(values):
    """A two-dimensional C array: one pair of braces for each row."""
    return ",\n    ".join("{" + rows(row, 32) + "}" for row in values)


def save(network, correct):
    """Write weights.h."""
    q1, c1, q2, c2, shift = network
    with open(os.path.join(HERE, "weights.h"), "w") as out:
        out.write(f"""// weights.h - made by train.py. Do not edit by hand.
// {correct:.2%} correct on the 10,000 MNIST test digits.

#define PIXELS 196
#define HIDDEN {HIDDEN}
#define HIDDEN_SHIFT {shift}

// weights_1[p][h] connects pixel p to neuron h. The last two rows are the
// biases again, for the accelerator: 255 x first + second = bias_1.
static const _Alignas(4) int8_t weights_1[PIXELS + 2][HIDDEN] = {{
    {table(with_bias(q1, c1))}
}};
static const int32_t bias_1[HIDDEN] = {{
    {rows(c1, 8)}
}};

// weights_2[h][d] connects neuron h to digit d. The last two rows are the
// biases, as above. Two zeros after each row make it 3 whole words.
static const _Alignas(4) int8_t weights_2[HIDDEN + 2][12] = {{
    {table(with_bias(q2, c2))}
}};
static const int32_t bias_2[10] = {{
    {rows(c2, 5)}
}};
""")


def main():
    images, labels = load(sys.argv[1], "train")
    test_images, test_labels = load(sys.argv[1], "t10k")
    params = train(images, labels)
    x = shrink(test_images)
    hidden = np.maximum(x / 255 @ params[0] + params[1], 0)
    decimal = ((hidden @ params[2] + params[3]).argmax(1) == test_labels).mean()
    network = to_integers(params, shrink(images))
    whole = (classify(network, x).argmax(1) == test_labels).mean()
    print(f"Correct on the 10,000 test digits: {decimal:.2%} with decimals, "
          f"{whole:.2%} with whole numbers")
    save(network, whole)


if __name__ == "__main__":
    main()
